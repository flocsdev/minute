/// One state vocabulary for every surface that describes a model file.
///
/// Plain Dart: the words are decided here, and the widgets only paint them.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/models/model_selection.dart';
import 'package:minute/features/settings/model_state_line.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/shared/formatters.dart';

import 'settings_fixtures.dart';

void main() {
  test('a file doing jobs names them, and says it is on the phone', () {
    final line = describeModel(
      ModelTile(status: present(lfm25_1_2b)),
      usedBy: const [ModelRole.cleanup, ModelRole.summary],
    );
    expect(line.tag, 'IN USE');
    expect(line.tone, ModelTone.inUse);
    expect(line.detail, '702 MB on phone for cleanup and summaries');
  });

  test('an idle file is ON PHONE, with what it occupies', () {
    final line = describeModel(ModelTile(status: present(lfm25_1_2b)));
    expect(line.tag, 'ON PHONE');
    expect(line.detail, '702 MB on phone');
  });

  test('the voice detector is always in use', () {
    final line = describeModel(ModelTile(status: present(sileroVad)));
    expect(line.tag, 'IN USE');
    expect(line.detail, endsWith('on phone for every recording'));
  });

  test('an absent file has no tag, and its size says it is a cost', () {
    final line = describeModel(ModelTile(status: absent(senseVoiceSmallInt8)));
    expect(line.tag, isNull);
    expect(
      line.detail,
      '${formatBytes(senseVoiceSmallInt8.totalBytes)} to download',
    );
  });

  test('too large states the fact about this phone', () {
    final line = describeModel(
      ModelTile(status: absent(gemma4E2b, available: false)),
      reading: const MemoryReading(totalBytes: 6 * gb, availableBytes: gb),
    );
    expect(line.tag, 'TOO LARGE');
    expect(
      line.detail,
      'Needs a phone with 8 GB, this one has 6 GB. '
      'The file is ${formatBytes(gemma4E2b.totalBytes)}.',
    );
  });

  test('a failed download is a failure, and says what was kept', () {
    final line = describeModel(
      ModelTile(
        status: absent(lfm25_1_2b, bytesOnDisk: 112 * 1024 * 1024),
        errorMessage: 'Download interrupted.',
      ),
    );
    expect(line.tag, 'FAILED');
    expect(line.tone, ModelTone.failed);
    expect(line.detail, contains('112 MB kept — it will resume.'));
  });

  test('a transfer in flight outranks everything else', () {
    final tile = ModelTile(
      status: absent(senseVoiceSmallInt8),
      download: const DownloadProgress(
        modelName: 'SenseVoice',
        fileName: 'model.int8.onnx',
        receivedBytes: 1,
        totalBytes: 2,
      ),
      errorMessage: 'An earlier attempt failed.',
    );
    expect(describeModel(tile).tag, 'DOWNLOADING');
    expect(shelfFor(tile), ModelShelf.downloading);
  });

  test('a file this build cannot run is on the phone, and says why', () {
    final tile = ModelTile(
      status: absent(lfm25_1_2b, state: ModelState.unsupported),
    );
    expect(describeModel(tile).tag, 'NOT YET');
    expect(shelfFor(tile), ModelShelf.onPhone);
  });
}
