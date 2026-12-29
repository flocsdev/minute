import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_verifier.dart';

void main() {
  late Directory tmp;
  const verifier = ModelVerifier();

  setUp(() => tmp = Directory.systemTemp.createTempSync('minute_verifier'));
  tearDown(() => tmp.deleteSync(recursive: true));

  File write(String name, String contents) =>
      File('${tmp.path}/$name')..writeAsStringSync(contents);

  // sha256('hello') — the known-good pair every case below is built from.
  const payload = 'hello';
  const payloadSha =
      '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824';
  const asset = ModelAsset(
    fileName: 'model.int8.onnx',
    url: 'https://example.invalid/model.int8.onnx',
    expectedBytes: 5,
    expectedSha256: payloadSha,
  );

  group('cheap tier', () {
    test('a missing file is absent', () {
      expect(
        verifier.checkSize(File('${tmp.path}/nope'), asset),
        VerificationResult.absent,
      );
    });

    test('a short file is absent, not corrupt — it is resumable', () {
      expect(
        verifier.checkSize(write('m', 'hel'), asset),
        VerificationResult.absent,
      );
    });

    test('an exact byte count passes the cheap tier', () {
      expect(
        verifier.checkSize(write('m', payload), asset),
        VerificationResult.sizeMatches,
      );
    });

    test('a longer file is corrupt', () {
      expect(
        verifier.checkSize(write('m', 'hello there'), asset),
        VerificationResult.corrupt,
      );
    });

    test('the cheap tier does not read contents', () {
      // Right length, wrong bytes: the cheap tier cannot tell, and says so by
      // reporting sizeMatches rather than verified.
      expect(
        verifier.checkSize(write('m', 'HELLO'), asset),
        VerificationResult.sizeMatches,
      );
    });
  });

  group('full tier', () {
    test('matching contents verify', () async {
      expect(
        await verifier.verify(write('m', payload), asset),
        VerificationResult.verified,
      );
    });

    test('right size but wrong contents is corrupt', () async {
      expect(
        await verifier.verify(write('m', 'HELLO'), asset),
        VerificationResult.corrupt,
      );
    });

    test('a missing file short-circuits without hashing', () async {
      expect(
        await verifier.verify(File('${tmp.path}/nope'), asset),
        VerificationResult.absent,
      );
    });

    test('verification does not delete the file', () async {
      // Deleting is the caller's decision; verification is a pure question.
      final file = write('m', 'HELLO');
      await verifier.verify(file, asset);
      expect(file.existsSync(), isTrue);
    });

    test('an uppercase expected digest still matches', () async {
      const upper = ModelAsset(
        fileName: 'm',
        url: 'https://example.invalid/m',
        expectedBytes: 5,
        expectedSha256:
            '2CF24DBA5FB0A30E26E83B2AC5B9E29E1B161E5C1FA7425E73043362938B9824',
      );
      expect(
        await verifier.verify(write('m', payload), upper),
        VerificationResult.verified,
      );
    });

    test('hashing streams rather than reading the file whole', () async {
      // 8 MB spans more than one chunk of openRead's default size, which is
      // the property that keeps a 237 MB model from being read into memory.
      final big = File('${tmp.path}/big')
        ..writeAsBytesSync(List<int>.filled(8 * 1024 * 1024, 7));
      final digest = await verifier.sha256OfFile(big);
      expect(digest, hasLength(64));
      expect(digest, matches(RegExp(r'^[0-9a-f]{64}$')));
    });
  });

  group('catalog', () {
    test('SenseVoice declares both assets with real sizes', () {
      expect(senseVoiceSmallInt8.assets, hasLength(2));
      for (final a in senseVoiceSmallInt8.assets) {
        expect(a.expectedBytes, greaterThan(0));
        expect(a.expectedSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(a.url, startsWith('https://'));
      }
    });

    test('SenseVoice is about 228 MiB to download', () {
      // The files as fetched, not the smaller .tar.bz2 on the release page.
      expect(
        senseVoiceSmallInt8.totalBytes / (1024 * 1024),
        closeTo(228.5, 0.5),
      );
    });
  });
}
