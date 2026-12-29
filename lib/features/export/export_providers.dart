/// Export's one dependency edge.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import 'export_service.dart';

final exportServiceProvider = Provider<ExportService>(
  (ref) => ExportService(
    library: ref.watch(recordingRepositoryProvider),
    index: ref.watch(indexRepositoryProvider),
  ),
);
