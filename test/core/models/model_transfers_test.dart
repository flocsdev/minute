import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' show Config;
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/llm/local/llm_model_traits.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/models/transfer_engine.dart';
import 'package:minute/core/result.dart';
import 'package:path/path.dart' as p;

import '../../support/fakes.dart';

/// Invented weights. The contents only have to hash to what the spec says.
const _vadBody = 'pretend voice activity weights';
const _encoderBody = 'pretend encoder weights, somewhat longer';
const _tokensBody = 'a\nb\nc\n';

ModelAsset _asset(String fileName, String body, {String? sha}) => ModelAsset(
  fileName: fileName,
  url: 'https://example.invalid/$fileName',
  expectedBytes: utf8.encode(body).length,
  expectedSha256: sha ?? sha256.convert(utf8.encode(body)).toString(),
);

final _vad = ModelSpec(
  id: 'test-vad',
  kind: ModelKind.vad,
  displayName: 'Test VAD',
  subtitle: 'test',
  licence: ModelLicence.mit,
  assets: [_asset('vad.onnx', _vadBody)],
);

final _asr = ModelSpec(
  id: 'test-asr',
  kind: ModelKind.asr,
  displayName: 'Test ASR',
  subtitle: 'test',
  licence: ModelLicence.mit,
  assets: [
    _asset('model.onnx', _encoderBody),
    _asset('tokens.txt', _tokensBody),
  ],
);

/// Right size, wrong contents.
final _liar = ModelSpec(
  id: 'test-liar',
  kind: ModelKind.vad,
  displayName: 'Test Liar',
  subtitle: 'test',
  licence: ModelLicence.mit,
  assets: [_asset('liar.onnx', _vadBody, sha: '0' * 64)],
);

/// Written by a language engine that keeps caches of its own.
ModelSpec _llm({String? retiredBecause}) => ModelSpec(
  id: 'test-llm',
  kind: ModelKind.llm,
  displayName: 'Test LLM',
  subtitle: 'test',
  licence: ModelLicence.mit,
  assets: [_asset('chat.litertlm', _vadBody)],
  llmBackend: retiredBecause == null ? LlmBackend.gpu : null,
  retiredBecause: retiredBecause,
);

final _retired = _llm(retiredBecause: 'The engine no longer reads it.');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  late FakeTransferEngine engine;
  late AppDatabase db;
  late ModelRegistry registry;
  late ModelTransfers transfers;

  ModelTransfers build() => ModelTransfers(
    engine: engine,
    registry: registry,
    catalog: [_vad, _asr, _liar, _retired],
    progressInterval: const Duration(milliseconds: 20),
    stallGrace: Duration.zero,
    sweepLegacyPartials: () async {},
  );

  /// What the OS does when a transfer finishes: the file appears, then it
  /// says so.
  Future<void> land(ModelSpec spec, String fileName, String body) async {
    final file = File(p.join(support.path, 'models', spec.id, fileName));
    await file.parent.create(recursive: true);
    await file.writeAsString(body);
    engine.liveIds.remove(TransferRequest.idFor(spec.id, fileName));
    engine.emit(
      TransferChanged(
        TransferRequest.idFor(spec.id, fileName),
        TransferOutcome.complete,
      ),
    );
  }

  /// Lets the coordinator's awaits run.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 40));

  setUp(() async {
    support = await Directory.systemTemp.createTemp('minute_transfers');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => support.path,
        );
    engine = FakeTransferEngine();
    db = AppDatabase.memory();
    registry = ModelRegistry(database: db, downloader: ModelDownloader());
    transfers = build();
  });

  tearDown(() async {
    transfers.dispose();
    await db.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await support.delete(recursive: true);
  });

  group('a download', () {
    test('lands, is verified once, and is recorded as verified', () async {
      final result = transfers.download(_vad);
      await settle();

      expect(engine.enqueued.single.taskId, 'test-vad/vad.onnx');
      expect(engine.enqueued.single.directory, p.join('models', 'test-vad'));
      expect(transfers.current['test-vad']?.phase, DownloadPhase.downloading);

      await land(_vad, 'vad.onnx', _vadBody);

      expect(await result, isA<Ok<void>>());
      expect((await registry.statusOf(_vad)).isUsable, isTrue);
      expect(transfers.current, isEmpty);
      expect(engine.forgotten, contains('test-vad/vad.onnx'));
    });

    test('is not fetched or hashed again once verified', () async {
      final first = transfers.download(_vad);
      await settle();
      await land(_vad, 'vad.onnx', _vadBody);
      await first;
      engine.enqueued.clear();

      final again = await transfers.download(_vad);

      expect(again, isA<Ok<void>>());
      expect(engine.enqueued, isEmpty);
    });

    test('asked for twice is one job, not two writers', () async {
      final a = transfers.download(_asr);
      final b = transfers.download(_asr);
      await settle();

      expect(engine.enqueued.map((r) => r.taskId), [
        'test-asr/model.onnx',
        'test-asr/tokens.txt',
      ]);

      await land(_asr, 'model.onnx', _encoderBody);
      await land(_asr, 'tokens.txt', _tokensBody);

      expect(await a, isA<Ok<void>>());
      expect(await b, isA<Ok<void>>());
    });

    test('skips files that are already in place', () async {
      final file = File(
        p.join(support.path, 'models', 'test-asr', 'model.onnx'),
      );
      await file.parent.create(recursive: true);
      await file.writeAsString(_encoderBody);

      final result = transfers.download(_asr);
      await settle();

      expect(engine.enqueued.single.fileName, 'tokens.txt');
      await land(_asr, 'tokens.txt', _tokensBody);
      expect(await result, isA<Ok<void>>());
    });

    test('a file at 100% is not verified until the OS has moved it', () async {
      final result = transfers.download(_vad);
      await settle();

      engine.emit(const TransferProgressed('test-vad/vad.onnx', 1));
      await settle();

      // Not verifying yet: the OS has the bytes but has not put the file in
      // place, and hashing now would hash nothing.
      expect(transfers.current['test-vad']?.phase, DownloadPhase.downloading);

      await land(_vad, 'vad.onnx', _vadBody);
      expect(await result, isA<Ok<void>>());
    });

    test('a checksum mismatch fails, removes the file, and says so', () async {
      final result = transfers.download(_liar);
      await settle();
      await land(_liar, 'liar.onnx', _vadBody);

      final failure = (await result).failureOrNull;
      expect(failure?.kind, FailureKind.modelCorrupt);
      expect(
        File(
          p.join(support.path, 'models', 'test-liar', 'liar.onnx'),
        ).existsSync(),
        isFalse,
      );
      expect(transfers.current['test-liar']?.phase, DownloadPhase.failed);
    });
  });

  group('progress', () {
    test('is coalesced: a flood of updates is a few emissions', () async {
      final emissions = <Map<String, ModelDownload>>[];
      final sub = transfers.changes.listen(emissions.add);

      unawaited(transfers.download(_vad));
      await settle();
      emissions.clear();

      for (var i = 1; i <= 500; i++) {
        engine.emit(TransferProgressed('test-vad/vad.onnx', i / 1000));
      }
      await settle();

      expect(emissions.length, lessThanOrEqualTo(2));
      expect(
        emissions.last['test-vad']?.receivedBytes,
        (_vad.totalBytes * 0.5).round(),
      );
      await sub.cancel();
    });

    test(
      'is summed across a model\'s files and never goes backwards',
      () async {
        unawaited(transfers.download(_asr));
        await settle();

        engine
          ..emit(const TransferProgressed('test-asr/model.onnx', 0.5))
          ..emit(const TransferProgressed('test-asr/tokens.txt', 1))
          // A retry that restarted the file must not pull the bar back.
          ..emit(const TransferProgressed('test-asr/model.onnx', 0.1));
        await settle();

        final encoder = utf8.encode(_encoderBody).length;
        final tokens = utf8.encode(_tokensBody).length;
        expect(
          transfers.current['test-asr']?.receivedBytes,
          (encoder * 0.5).round() + tokens,
        );
      },
    );

    test(
      'says when it is waiting on the connection, and when it is not',
      () async {
        unawaited(transfers.download(_vad));
        await settle();

        engine.emit(
          const TransferChanged('test-vad/vad.onnx', TransferOutcome.waiting),
        );
        expect(transfers.current['test-vad']?.phase, DownloadPhase.waiting);

        engine.emit(const TransferProgressed('test-vad/vad.onnx', 0.3));
        expect(transfers.current['test-vad']?.phase, DownloadPhase.downloading);
      },
    );

    test('ensureAll goes smallest first and reports each model', () async {
      final seen = <String>{};
      final all = transfers.ensureAll([
        _asr,
        _vad,
      ], onProgress: (d) => seen.add(d.spec.id));
      await settle();
      expect(engine.enqueued.single.taskId, 'test-vad/vad.onnx');

      await land(_vad, 'vad.onnx', _vadBody);
      await settle();
      await land(_asr, 'model.onnx', _encoderBody);
      await land(_asr, 'tokens.txt', _tokensBody);

      expect(await all, isA<Ok<void>>());
      expect(seen, containsAll(['test-vad', 'test-asr']));
    });
  });

  group('stopping', () {
    test('cancel is not reported as a failure', () async {
      final result = transfers.download(_asr);
      await settle();

      await transfers.cancel(_asr);

      expect((await result).failureOrNull?.kind, FailureKind.cancelled);
      expect(engine.cancelled, contains('test-asr/model.onnx'));
      expect(transfers.current, isEmpty);
    });

    test('a failed transfer stays on the row until it is tried again', () async {
      final result = transfers.download(_asr);
      await settle();

      engine.emit(
        const TransferChanged(
          'test-asr/model.onnx',
          TransferOutcome.failed,
          message: 'socket closed',
        ),
      );

      expect(
        (await result).failureOrNull?.kind,
        FailureKind.networkUnavailable,
      );
      // Its sibling is stopped too, so a failed model is not still downloading.
      expect(engine.cancelled, contains('test-asr/tokens.txt'));
      expect(transfers.current['test-asr']?.phase, DownloadPhase.failed);

      unawaited(transfers.download(_asr));
      await settle();
      expect(transfers.current['test-asr']?.phase, DownloadPhase.downloading);
    });

    test('an OS that refuses the transfer is a failure, not a hang', () async {
      engine.accepts = false;
      final result = await transfers.download(_vad);
      expect(result.failureOrNull?.kind, FailureKind.networkUnavailable);
    });
  });

  group('across launches', () {
    test('attaches to a transfer the OS is still running', () async {
      engine
        ..liveIds.add('test-vad/vad.onnx')
        ..trackedRecords.add(
          const TrackedTransfer(
            taskId: 'test-vad/vad.onnx',
            modelId: 'test-vad',
            finished: false,
          ),
        );

      await transfers.start();
      await settle();

      expect(transfers.current['test-vad']?.phase, DownloadPhase.downloading);
      expect(engine.enqueued, isEmpty, reason: 'attached, not restarted');

      await land(_vad, 'vad.onnx', _vadBody);
      await settle();
      expect((await registry.statusOf(_vad)).isUsable, isTrue);
    });

    test('enqueues again a transfer the OS lost with the process', () async {
      engine.trackedRecords.add(
        const TrackedTransfer(
          taskId: 'test-vad/vad.onnx',
          modelId: 'test-vad',
          finished: false,
        ),
      );

      await transfers.start();
      await settle();

      expect(engine.enqueued.single.taskId, 'test-vad/vad.onnx');
    });

    test('verifies a file that finished while the app was dead', () async {
      final file = File(p.join(support.path, 'models', 'test-vad', 'vad.onnx'));
      await file.parent.create(recursive: true);
      await file.writeAsString(_vadBody);
      engine.trackedRecords.add(
        const TrackedTransfer(
          taskId: 'test-vad/vad.onnx',
          modelId: 'test-vad',
          finished: true,
        ),
      );

      await transfers.start();
      await settle();

      expect(engine.enqueued, isEmpty);
      expect((await registry.statusOf(_vad)).isUsable, isTrue);
    });

    test(
      'says so when one ended while the app was dead, without retrying',
      () async {
        engine.trackedRecords.add(
          const TrackedTransfer(
            taskId: 'test-vad/vad.onnx',
            modelId: 'test-vad',
            finished: true,
          ),
        );

        await transfers.start();
        await settle();

        expect(engine.enqueued, isEmpty);
        expect(transfers.current['test-vad']?.phase, DownloadPhase.failed);
        expect(engine.forgotten, contains('test-vad/vad.onnx'));
      },
    );

    test(
      'reconcile re-enqueues what the OS dropped while in background',
      () async {
        unawaited(transfers.download(_vad));
        await settle();
        expect(engine.enqueued, hasLength(1));

        // The process was killed under memory pressure; the OS lost it.
        engine.liveIds.clear();
        await transfers.reconcile();

        expect(engine.enqueued, hasLength(2));
      },
    );

    test('drops the unfinished download of a retired model', () async {
      // Started by the version before the one that retired it. Finishing it
      // would spend gigabytes on a file nothing here can load.
      engine
        ..liveIds.add('test-llm/chat.litertlm')
        ..trackedRecords.add(
          const TrackedTransfer(
            taskId: 'test-llm/chat.litertlm',
            modelId: 'test-llm',
            finished: false,
          ),
        );

      await transfers.start();
      await settle();

      expect(engine.cancelled, ['test-llm/chat.litertlm']);
      expect(engine.forgotten, contains('test-llm/chat.litertlm'));
      expect(engine.enqueued, isEmpty);
      expect(transfers.current, isEmpty);
    });

    test('reconcile leaves a transfer the OS still has alone', () async {
      unawaited(transfers.download(_vad));
      await settle();

      await transfers.reconcile();

      expect(engine.enqueued, hasLength(1));
    });
  });

  group("the language engine's caches", () {
    final llm = _llm();

    Future<File> write(String path, String body) async {
      final file = File(p.join(support.path, path));
      await file.parent.create(recursive: true);
      return file.writeAsString(body);
    }

    test('count towards the model, and go with it', () async {
      final model = await write(
        p.join('models', 'test-llm', 'chat.litertlm'),
        _vadBody,
      );
      final cache = await write('chat.litertlm.xnnpack_cache', '12345');
      final other = await write('other.litertlm.xnnpack_cache', '12');

      final status = await registry.statusOf(llm);
      expect(status.bytesOnDisk, llm.totalBytes + 5);

      await ModelDownloader().remove(llm);
      expect(model.existsSync(), isFalse);
      expect(cache.existsSync(), isFalse);
      expect(other.existsSync(), isTrue, reason: "another model's");
    });

    test('left behind, they do not read as a partial download', () async {
      await write('chat.litertlm.xnnpack_cache', '12345');
      final status = await registry.statusOf(llm);
      expect(status.state, ModelState.absent);
      expect(status.bytesOnDisk, 5);
    });
  });

  test('partial downloads are kept out of the directory another package '
      'sweeps', () async {
    // It deletes partials lying directly in Application Support, and does not
    // look inside directories. A paused download there would be lost.
    final [(key, path)] = await BackgroundTransferEngine.androidConfig();
    expect(key, Config.tempFilePath);
    expect(p.dirname(path as String), support.path);
  });
}
