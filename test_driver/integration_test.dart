/// Driver for `flutter drive`, which is how the device gates run in profile
/// mode — `flutter test` builds debug only, and a debug build's numbers are
/// not the numbers (docs/eng/07-testing.md §3).
///
/// ```sh
/// flutter drive --driver=test_driver/integration_test.dart \
///   --target=integration_test/asr_device_test.dart --profile -d <device>
/// ```
///
/// Both arguments below are load-bearing, and both defaults would have cost a
/// whole device session.
///
/// **`timeout`** defaults to 20 minutes. The agent gate runs forty questions
/// across several arms of a 4B model on a phone; it does not finish in twenty
/// minutes, and when the driver gives up mid-run the measurement is simply gone.
///
/// **`writeResponseOnFailure`** defaults to *false*, which means a run that
/// fails — including one that fails by timing out — discards everything it
/// collected. An hour of device time, no artifact. The harness emits results
/// into `binding.reportData` after every question precisely so that a run which
/// dies at question 31 still yields thirty; that is only true if the driver
/// writes the data out on the failure path too.
///
/// Results land in `build/integration_response_data.json`.
///
/// **`flutter drive` uninstalls the app when it is done**, and Android deletes
/// the app's data with it: recordings, chunk audio, the database, downloaded
/// models. Never point it at a phone whose Minute data matters. Seen on
/// 2026-10-06 on the reference S23.
library;

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(hours: 2),
  writeResponseOnFailure: true,
);
