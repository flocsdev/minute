/// Models for an on-device gate, fetched the way the app fetches them.
///
/// Through the OS transfer service, and verified by SHA-256 before any test
/// loads them. One instance per run: the transfer service delivers events to
/// a single listener per group.
library;

import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/models/transfer_engine.dart';

/// In-memory table, so every run re-verifies — a gate should not trust a
/// verdict it did not reach itself.
final ModelTransfers deviceModels = ModelTransfers(
  engine: BackgroundTransferEngine(),
  registry: ModelRegistry(
    database: AppDatabase.memory(),
    downloader: ModelDownloader(),
  ),
);
