// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $RecordingsTable extends Recordings
    with TableInfo<$RecordingsTable, RecordingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecordingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _uuidMeta = const VerificationMeta('uuid');
  @override
  late final GeneratedColumn<String> uuid = GeneratedColumn<String>(
    'uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleIsAutoMeta = const VerificationMeta(
    'titleIsAuto',
  );
  @override
  late final GeneratedColumn<bool> titleIsAuto = GeneratedColumn<bool>(
    'title_is_auto',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("title_is_auto" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<int> startedAt = GeneratedColumn<int>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endedAtMeta = const VerificationMeta(
    'endedAt',
  );
  @override
  late final GeneratedColumn<int> endedAt = GeneratedColumn<int>(
    'ended_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  late final GeneratedColumnWithTypeConverter<RecordingKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<RecordingKind>($RecordingsTable.$converterkind);
  static const VerificationMeta _audioPathMeta = const VerificationMeta(
    'audioPath',
  );
  @override
  late final GeneratedColumn<String> audioPath = GeneratedColumn<String>(
    'audio_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _audioBytesMeta = const VerificationMeta(
    'audioBytes',
  );
  @override
  late final GeneratedColumn<int> audioBytes = GeneratedColumn<int>(
    'audio_bytes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _audioRetainedMeta = const VerificationMeta(
    'audioRetained',
  );
  @override
  late final GeneratedColumn<bool> audioRetained = GeneratedColumn<bool>(
    'audio_retained',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("audio_retained" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _asrModelIdMeta = const VerificationMeta(
    'asrModelId',
  );
  @override
  late final GeneratedColumn<String> asrModelId = GeneratedColumn<String>(
    'asr_model_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _asrLanguageMeta = const VerificationMeta(
    'asrLanguage',
  );
  @override
  late final GeneratedColumn<String> asrLanguage = GeneratedColumn<String>(
    'asr_language',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _llmModelIdMeta = const VerificationMeta(
    'llmModelId',
  );
  @override
  late final GeneratedColumn<String> llmModelId = GeneratedColumn<String>(
    'llm_model_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _effectiveSampleRateMeta =
      const VerificationMeta('effectiveSampleRate');
  @override
  late final GeneratedColumn<int> effectiveSampleRate = GeneratedColumn<int>(
    'effective_sample_rate',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<RecordingLifecycle, String>
  state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  ).withConverter<RecordingLifecycle>($RecordingsTable.$converterstate);
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _indexedAtMeta = const VerificationMeta(
    'indexedAt',
  );
  @override
  late final GeneratedColumn<int> indexedAt = GeneratedColumn<int>(
    'indexed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _summaryPendingSinceMeta =
      const VerificationMeta('summaryPendingSince');
  @override
  late final GeneratedColumn<int> summaryPendingSince = GeneratedColumn<int>(
    'summary_pending_since',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _summaryAttemptsMeta = const VerificationMeta(
    'summaryAttempts',
  );
  @override
  late final GeneratedColumn<int> summaryAttempts = GeneratedColumn<int>(
    'summary_attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  late final GeneratedColumnWithTypeConverter<SummaryShape?, String>
  summaryShape = GeneratedColumn<String>(
    'summary_shape',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  ).withConverter<SummaryShape?>($RecordingsTable.$convertersummaryShapen);
  static const VerificationMeta _importedFromMeta = const VerificationMeta(
    'importedFrom',
  );
  @override
  late final GeneratedColumn<String> importedFrom = GeneratedColumn<String>(
    'imported_from',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _embeddedAtMeta = const VerificationMeta(
    'embeddedAt',
  );
  @override
  late final GeneratedColumn<int> embeddedAt = GeneratedColumn<int>(
    'embedded_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    uuid,
    title,
    titleIsAuto,
    startedAt,
    endedAt,
    durationMs,
    kind,
    audioPath,
    audioBytes,
    audioRetained,
    asrModelId,
    asrLanguage,
    llmModelId,
    effectiveSampleRate,
    state,
    errorMessage,
    indexedAt,
    summaryPendingSince,
    summaryAttempts,
    summaryShape,
    importedFrom,
    embeddedAt,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recordings';
  @override
  VerificationContext validateIntegrity(
    Insertable<RecordingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('uuid')) {
      context.handle(
        _uuidMeta,
        uuid.isAcceptableOrUnknown(data['uuid']!, _uuidMeta),
      );
    } else if (isInserting) {
      context.missing(_uuidMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('title_is_auto')) {
      context.handle(
        _titleIsAutoMeta,
        titleIsAuto.isAcceptableOrUnknown(
          data['title_is_auto']!,
          _titleIsAutoMeta,
        ),
      );
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('ended_at')) {
      context.handle(
        _endedAtMeta,
        endedAt.isAcceptableOrUnknown(data['ended_at']!, _endedAtMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('audio_path')) {
      context.handle(
        _audioPathMeta,
        audioPath.isAcceptableOrUnknown(data['audio_path']!, _audioPathMeta),
      );
    }
    if (data.containsKey('audio_bytes')) {
      context.handle(
        _audioBytesMeta,
        audioBytes.isAcceptableOrUnknown(data['audio_bytes']!, _audioBytesMeta),
      );
    }
    if (data.containsKey('audio_retained')) {
      context.handle(
        _audioRetainedMeta,
        audioRetained.isAcceptableOrUnknown(
          data['audio_retained']!,
          _audioRetainedMeta,
        ),
      );
    }
    if (data.containsKey('asr_model_id')) {
      context.handle(
        _asrModelIdMeta,
        asrModelId.isAcceptableOrUnknown(
          data['asr_model_id']!,
          _asrModelIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_asrModelIdMeta);
    }
    if (data.containsKey('asr_language')) {
      context.handle(
        _asrLanguageMeta,
        asrLanguage.isAcceptableOrUnknown(
          data['asr_language']!,
          _asrLanguageMeta,
        ),
      );
    }
    if (data.containsKey('llm_model_id')) {
      context.handle(
        _llmModelIdMeta,
        llmModelId.isAcceptableOrUnknown(
          data['llm_model_id']!,
          _llmModelIdMeta,
        ),
      );
    }
    if (data.containsKey('effective_sample_rate')) {
      context.handle(
        _effectiveSampleRateMeta,
        effectiveSampleRate.isAcceptableOrUnknown(
          data['effective_sample_rate']!,
          _effectiveSampleRateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_effectiveSampleRateMeta);
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
      );
    }
    if (data.containsKey('indexed_at')) {
      context.handle(
        _indexedAtMeta,
        indexedAt.isAcceptableOrUnknown(data['indexed_at']!, _indexedAtMeta),
      );
    }
    if (data.containsKey('summary_pending_since')) {
      context.handle(
        _summaryPendingSinceMeta,
        summaryPendingSince.isAcceptableOrUnknown(
          data['summary_pending_since']!,
          _summaryPendingSinceMeta,
        ),
      );
    }
    if (data.containsKey('summary_attempts')) {
      context.handle(
        _summaryAttemptsMeta,
        summaryAttempts.isAcceptableOrUnknown(
          data['summary_attempts']!,
          _summaryAttemptsMeta,
        ),
      );
    }
    if (data.containsKey('imported_from')) {
      context.handle(
        _importedFromMeta,
        importedFrom.isAcceptableOrUnknown(
          data['imported_from']!,
          _importedFromMeta,
        ),
      );
    }
    if (data.containsKey('embedded_at')) {
      context.handle(
        _embeddedAtMeta,
        embeddedAt.isAcceptableOrUnknown(data['embedded_at']!, _embeddedAtMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  RecordingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RecordingRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      uuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uuid'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      titleIsAuto: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}title_is_auto'],
      )!,
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}started_at'],
      )!,
      endedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ended_at'],
      ),
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      kind: $RecordingsTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      audioPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audio_path'],
      ),
      audioBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}audio_bytes'],
      ),
      audioRetained: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}audio_retained'],
      )!,
      asrModelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}asr_model_id'],
      )!,
      asrLanguage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}asr_language'],
      ),
      llmModelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}llm_model_id'],
      ),
      effectiveSampleRate: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}effective_sample_rate'],
      )!,
      state: $RecordingsTable.$converterstate.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}state'],
        )!,
      ),
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      indexedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}indexed_at'],
      ),
      summaryPendingSince: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}summary_pending_since'],
      ),
      summaryAttempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}summary_attempts'],
      )!,
      summaryShape: $RecordingsTable.$convertersummaryShapen.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}summary_shape'],
        ),
      ),
      importedFrom: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}imported_from'],
      ),
      embeddedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}embedded_at'],
      ),
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $RecordingsTable createAlias(String alias) {
    return $RecordingsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<RecordingKind, String, String> $converterkind =
      const EnumNameConverter<RecordingKind>(RecordingKind.values);
  static JsonTypeConverter2<RecordingLifecycle, String, String>
  $converterstate = const EnumNameConverter<RecordingLifecycle>(
    RecordingLifecycle.values,
  );
  static JsonTypeConverter2<SummaryShape, String, String>
  $convertersummaryShape = const EnumNameConverter<SummaryShape>(
    SummaryShape.values,
  );
  static JsonTypeConverter2<SummaryShape?, String?, String?>
  $convertersummaryShapen = JsonTypeConverter2.asNullable(
    $convertersummaryShape,
  );
}

class RecordingRow extends DataClass implements Insertable<RecordingRow> {
  final int id;

  /// Stable across export and any future sync; the integer id is not.
  final String uuid;
  final String title;

  /// Whether [title] is still the timestamp a new recording starts with, and so
  /// may be replaced by the one its next summary comes with (schema v12).
  ///
  /// False for good once the recording has a name: from a summary, from the
  /// meeting in the calendar, from a rename, or from the file an import came
  /// as. Not even a rewrite changes a name a summary gave, because archive paths
  /// are built from the title and the citations in saved answers point at those
  /// paths.
  final bool titleIsAuto;
  final int startedAt;
  final int? endedAt;
  final int durationMs;
  final RecordingKind kind;

  /// Set only when the user chose to keep the audio at finalization.
  final String? audioPath;
  final int? audioBytes;
  final bool audioRetained;
  final String asrModelId;

  /// The language the recogniser was told, or null when it detected the
  /// language itself (schema v11).
  ///
  /// Recorded because the two read differently: a transcript the recogniser
  /// guessed the language of can wander between languages on short phrases,
  /// and one it was told cannot (`docs/eng/13-capture-quality-plan.md` §3).
  /// Every row before v11 is null, which is the truth — nothing could be told
  /// a language until then.
  final String? asrLanguage;
  final String? llmModelId;

  /// What the platform actually gave us, not what was requested. When a field
  /// report says the transcript is gibberish, this is the first thing to read
  /// — see `docs/eng/04-audio-capture.md` §2.
  final int effectiveSampleRate;
  final RecordingLifecycle state;
  final String? errorMessage;

  /// When the Phase 5 indexer last read this recording for entities.
  ///
  /// Null means never. This is the indexer's work queue, and it is a per-row
  /// column rather than a global cursor for two reasons: a high-water mark
  /// over `wiki_entries.sourceWatermark` would rescan forever any recording
  /// that produced no entities at all, and re-indexing exactly one recording
  /// should be an `UPDATE`, not a special case.
  final int? indexedAt;

  /// When this recording's summary became owed, or null when nothing is owed.
  ///
  /// The summary work queue, for the same reasons [indexedAt] is the indexer's:
  /// a per-row column survives the process. Summaries used to be an
  /// in-memory job fired after Stop, so a phone that killed the app mid-summary
  /// — or froze it, which Android does to a cached app ten seconds after the
  /// user leaves — simply never had one, and nothing said so. Set when a
  /// recording stops, cleared when the summary is written or given up on.
  final int? summaryPendingSince;

  /// Failed attempts since the summary became owed. Bounded, so a recording the
  /// model cannot summarize is not retried on every launch forever.
  final int summaryAttempts;

  /// What this recording is summarized as, or null until that is decided
  /// (schema v12).
  ///
  /// Written when the user picks one, and with every summary: a rewrite then
  /// keeps the shape, and the screen can name what it is showing. Null on a
  /// recording from before v12 even when it has a summary — nothing recorded
  /// what kind of conversation that was.
  final SummaryShape? summaryShape;

  /// The file this recording was imported from, as the user knew it
  /// (`Interview with Dana.m4a`). Null for everything recorded in the app.
  ///
  /// A name rather than a path: the original is the user's and stays where it
  /// was, and Minute only ever held a copy, which is deleted once the audio is
  /// in the recording's own chunk directory. Where a recording came from is a
  /// fact about it, and the archive says so (`docs/eng/10-import-export.md`).
  final String? importedFrom;

  /// When this recording's passages were last embedded for search by meaning,
  /// or null when they are owed.
  ///
  /// The embedding queue, the same shape as [indexedAt] and
  /// [summaryPendingSince]: a per-row column survives the process, and
  /// re-embedding one recording is an `UPDATE`. Nothing in Dart has to
  /// remember to clear it — triggers in `embeddings.drift` set it back to
  /// null whenever a transcript, a note or the title changes.
  final int? embeddedAt;
  final int? deletedAt;
  const RecordingRow({
    required this.id,
    required this.uuid,
    required this.title,
    required this.titleIsAuto,
    required this.startedAt,
    this.endedAt,
    required this.durationMs,
    required this.kind,
    this.audioPath,
    this.audioBytes,
    required this.audioRetained,
    required this.asrModelId,
    this.asrLanguage,
    this.llmModelId,
    required this.effectiveSampleRate,
    required this.state,
    this.errorMessage,
    this.indexedAt,
    this.summaryPendingSince,
    required this.summaryAttempts,
    this.summaryShape,
    this.importedFrom,
    this.embeddedAt,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['uuid'] = Variable<String>(uuid);
    map['title'] = Variable<String>(title);
    map['title_is_auto'] = Variable<bool>(titleIsAuto);
    map['started_at'] = Variable<int>(startedAt);
    if (!nullToAbsent || endedAt != null) {
      map['ended_at'] = Variable<int>(endedAt);
    }
    map['duration_ms'] = Variable<int>(durationMs);
    {
      map['kind'] = Variable<String>(
        $RecordingsTable.$converterkind.toSql(kind),
      );
    }
    if (!nullToAbsent || audioPath != null) {
      map['audio_path'] = Variable<String>(audioPath);
    }
    if (!nullToAbsent || audioBytes != null) {
      map['audio_bytes'] = Variable<int>(audioBytes);
    }
    map['audio_retained'] = Variable<bool>(audioRetained);
    map['asr_model_id'] = Variable<String>(asrModelId);
    if (!nullToAbsent || asrLanguage != null) {
      map['asr_language'] = Variable<String>(asrLanguage);
    }
    if (!nullToAbsent || llmModelId != null) {
      map['llm_model_id'] = Variable<String>(llmModelId);
    }
    map['effective_sample_rate'] = Variable<int>(effectiveSampleRate);
    {
      map['state'] = Variable<String>(
        $RecordingsTable.$converterstate.toSql(state),
      );
    }
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    if (!nullToAbsent || indexedAt != null) {
      map['indexed_at'] = Variable<int>(indexedAt);
    }
    if (!nullToAbsent || summaryPendingSince != null) {
      map['summary_pending_since'] = Variable<int>(summaryPendingSince);
    }
    map['summary_attempts'] = Variable<int>(summaryAttempts);
    if (!nullToAbsent || summaryShape != null) {
      map['summary_shape'] = Variable<String>(
        $RecordingsTable.$convertersummaryShapen.toSql(summaryShape),
      );
    }
    if (!nullToAbsent || importedFrom != null) {
      map['imported_from'] = Variable<String>(importedFrom);
    }
    if (!nullToAbsent || embeddedAt != null) {
      map['embedded_at'] = Variable<int>(embeddedAt);
    }
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    return map;
  }

  RecordingsCompanion toCompanion(bool nullToAbsent) {
    return RecordingsCompanion(
      id: Value(id),
      uuid: Value(uuid),
      title: Value(title),
      titleIsAuto: Value(titleIsAuto),
      startedAt: Value(startedAt),
      endedAt: endedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(endedAt),
      durationMs: Value(durationMs),
      kind: Value(kind),
      audioPath: audioPath == null && nullToAbsent
          ? const Value.absent()
          : Value(audioPath),
      audioBytes: audioBytes == null && nullToAbsent
          ? const Value.absent()
          : Value(audioBytes),
      audioRetained: Value(audioRetained),
      asrModelId: Value(asrModelId),
      asrLanguage: asrLanguage == null && nullToAbsent
          ? const Value.absent()
          : Value(asrLanguage),
      llmModelId: llmModelId == null && nullToAbsent
          ? const Value.absent()
          : Value(llmModelId),
      effectiveSampleRate: Value(effectiveSampleRate),
      state: Value(state),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      indexedAt: indexedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(indexedAt),
      summaryPendingSince: summaryPendingSince == null && nullToAbsent
          ? const Value.absent()
          : Value(summaryPendingSince),
      summaryAttempts: Value(summaryAttempts),
      summaryShape: summaryShape == null && nullToAbsent
          ? const Value.absent()
          : Value(summaryShape),
      importedFrom: importedFrom == null && nullToAbsent
          ? const Value.absent()
          : Value(importedFrom),
      embeddedAt: embeddedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(embeddedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory RecordingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RecordingRow(
      id: serializer.fromJson<int>(json['id']),
      uuid: serializer.fromJson<String>(json['uuid']),
      title: serializer.fromJson<String>(json['title']),
      titleIsAuto: serializer.fromJson<bool>(json['titleIsAuto']),
      startedAt: serializer.fromJson<int>(json['startedAt']),
      endedAt: serializer.fromJson<int?>(json['endedAt']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      kind: $RecordingsTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      audioPath: serializer.fromJson<String?>(json['audioPath']),
      audioBytes: serializer.fromJson<int?>(json['audioBytes']),
      audioRetained: serializer.fromJson<bool>(json['audioRetained']),
      asrModelId: serializer.fromJson<String>(json['asrModelId']),
      asrLanguage: serializer.fromJson<String?>(json['asrLanguage']),
      llmModelId: serializer.fromJson<String?>(json['llmModelId']),
      effectiveSampleRate: serializer.fromJson<int>(
        json['effectiveSampleRate'],
      ),
      state: $RecordingsTable.$converterstate.fromJson(
        serializer.fromJson<String>(json['state']),
      ),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      indexedAt: serializer.fromJson<int?>(json['indexedAt']),
      summaryPendingSince: serializer.fromJson<int?>(
        json['summaryPendingSince'],
      ),
      summaryAttempts: serializer.fromJson<int>(json['summaryAttempts']),
      summaryShape: $RecordingsTable.$convertersummaryShapen.fromJson(
        serializer.fromJson<String?>(json['summaryShape']),
      ),
      importedFrom: serializer.fromJson<String?>(json['importedFrom']),
      embeddedAt: serializer.fromJson<int?>(json['embeddedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'uuid': serializer.toJson<String>(uuid),
      'title': serializer.toJson<String>(title),
      'titleIsAuto': serializer.toJson<bool>(titleIsAuto),
      'startedAt': serializer.toJson<int>(startedAt),
      'endedAt': serializer.toJson<int?>(endedAt),
      'durationMs': serializer.toJson<int>(durationMs),
      'kind': serializer.toJson<String>(
        $RecordingsTable.$converterkind.toJson(kind),
      ),
      'audioPath': serializer.toJson<String?>(audioPath),
      'audioBytes': serializer.toJson<int?>(audioBytes),
      'audioRetained': serializer.toJson<bool>(audioRetained),
      'asrModelId': serializer.toJson<String>(asrModelId),
      'asrLanguage': serializer.toJson<String?>(asrLanguage),
      'llmModelId': serializer.toJson<String?>(llmModelId),
      'effectiveSampleRate': serializer.toJson<int>(effectiveSampleRate),
      'state': serializer.toJson<String>(
        $RecordingsTable.$converterstate.toJson(state),
      ),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'indexedAt': serializer.toJson<int?>(indexedAt),
      'summaryPendingSince': serializer.toJson<int?>(summaryPendingSince),
      'summaryAttempts': serializer.toJson<int>(summaryAttempts),
      'summaryShape': serializer.toJson<String?>(
        $RecordingsTable.$convertersummaryShapen.toJson(summaryShape),
      ),
      'importedFrom': serializer.toJson<String?>(importedFrom),
      'embeddedAt': serializer.toJson<int?>(embeddedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
    };
  }

  RecordingRow copyWith({
    int? id,
    String? uuid,
    String? title,
    bool? titleIsAuto,
    int? startedAt,
    Value<int?> endedAt = const Value.absent(),
    int? durationMs,
    RecordingKind? kind,
    Value<String?> audioPath = const Value.absent(),
    Value<int?> audioBytes = const Value.absent(),
    bool? audioRetained,
    String? asrModelId,
    Value<String?> asrLanguage = const Value.absent(),
    Value<String?> llmModelId = const Value.absent(),
    int? effectiveSampleRate,
    RecordingLifecycle? state,
    Value<String?> errorMessage = const Value.absent(),
    Value<int?> indexedAt = const Value.absent(),
    Value<int?> summaryPendingSince = const Value.absent(),
    int? summaryAttempts,
    Value<SummaryShape?> summaryShape = const Value.absent(),
    Value<String?> importedFrom = const Value.absent(),
    Value<int?> embeddedAt = const Value.absent(),
    Value<int?> deletedAt = const Value.absent(),
  }) => RecordingRow(
    id: id ?? this.id,
    uuid: uuid ?? this.uuid,
    title: title ?? this.title,
    titleIsAuto: titleIsAuto ?? this.titleIsAuto,
    startedAt: startedAt ?? this.startedAt,
    endedAt: endedAt.present ? endedAt.value : this.endedAt,
    durationMs: durationMs ?? this.durationMs,
    kind: kind ?? this.kind,
    audioPath: audioPath.present ? audioPath.value : this.audioPath,
    audioBytes: audioBytes.present ? audioBytes.value : this.audioBytes,
    audioRetained: audioRetained ?? this.audioRetained,
    asrModelId: asrModelId ?? this.asrModelId,
    asrLanguage: asrLanguage.present ? asrLanguage.value : this.asrLanguage,
    llmModelId: llmModelId.present ? llmModelId.value : this.llmModelId,
    effectiveSampleRate: effectiveSampleRate ?? this.effectiveSampleRate,
    state: state ?? this.state,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    indexedAt: indexedAt.present ? indexedAt.value : this.indexedAt,
    summaryPendingSince: summaryPendingSince.present
        ? summaryPendingSince.value
        : this.summaryPendingSince,
    summaryAttempts: summaryAttempts ?? this.summaryAttempts,
    summaryShape: summaryShape.present ? summaryShape.value : this.summaryShape,
    importedFrom: importedFrom.present ? importedFrom.value : this.importedFrom,
    embeddedAt: embeddedAt.present ? embeddedAt.value : this.embeddedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  RecordingRow copyWithCompanion(RecordingsCompanion data) {
    return RecordingRow(
      id: data.id.present ? data.id.value : this.id,
      uuid: data.uuid.present ? data.uuid.value : this.uuid,
      title: data.title.present ? data.title.value : this.title,
      titleIsAuto: data.titleIsAuto.present
          ? data.titleIsAuto.value
          : this.titleIsAuto,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      endedAt: data.endedAt.present ? data.endedAt.value : this.endedAt,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      kind: data.kind.present ? data.kind.value : this.kind,
      audioPath: data.audioPath.present ? data.audioPath.value : this.audioPath,
      audioBytes: data.audioBytes.present
          ? data.audioBytes.value
          : this.audioBytes,
      audioRetained: data.audioRetained.present
          ? data.audioRetained.value
          : this.audioRetained,
      asrModelId: data.asrModelId.present
          ? data.asrModelId.value
          : this.asrModelId,
      asrLanguage: data.asrLanguage.present
          ? data.asrLanguage.value
          : this.asrLanguage,
      llmModelId: data.llmModelId.present
          ? data.llmModelId.value
          : this.llmModelId,
      effectiveSampleRate: data.effectiveSampleRate.present
          ? data.effectiveSampleRate.value
          : this.effectiveSampleRate,
      state: data.state.present ? data.state.value : this.state,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      indexedAt: data.indexedAt.present ? data.indexedAt.value : this.indexedAt,
      summaryPendingSince: data.summaryPendingSince.present
          ? data.summaryPendingSince.value
          : this.summaryPendingSince,
      summaryAttempts: data.summaryAttempts.present
          ? data.summaryAttempts.value
          : this.summaryAttempts,
      summaryShape: data.summaryShape.present
          ? data.summaryShape.value
          : this.summaryShape,
      importedFrom: data.importedFrom.present
          ? data.importedFrom.value
          : this.importedFrom,
      embeddedAt: data.embeddedAt.present
          ? data.embeddedAt.value
          : this.embeddedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RecordingRow(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('title: $title, ')
          ..write('titleIsAuto: $titleIsAuto, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('durationMs: $durationMs, ')
          ..write('kind: $kind, ')
          ..write('audioPath: $audioPath, ')
          ..write('audioBytes: $audioBytes, ')
          ..write('audioRetained: $audioRetained, ')
          ..write('asrModelId: $asrModelId, ')
          ..write('asrLanguage: $asrLanguage, ')
          ..write('llmModelId: $llmModelId, ')
          ..write('effectiveSampleRate: $effectiveSampleRate, ')
          ..write('state: $state, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('indexedAt: $indexedAt, ')
          ..write('summaryPendingSince: $summaryPendingSince, ')
          ..write('summaryAttempts: $summaryAttempts, ')
          ..write('summaryShape: $summaryShape, ')
          ..write('importedFrom: $importedFrom, ')
          ..write('embeddedAt: $embeddedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    uuid,
    title,
    titleIsAuto,
    startedAt,
    endedAt,
    durationMs,
    kind,
    audioPath,
    audioBytes,
    audioRetained,
    asrModelId,
    asrLanguage,
    llmModelId,
    effectiveSampleRate,
    state,
    errorMessage,
    indexedAt,
    summaryPendingSince,
    summaryAttempts,
    summaryShape,
    importedFrom,
    embeddedAt,
    deletedAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RecordingRow &&
          other.id == this.id &&
          other.uuid == this.uuid &&
          other.title == this.title &&
          other.titleIsAuto == this.titleIsAuto &&
          other.startedAt == this.startedAt &&
          other.endedAt == this.endedAt &&
          other.durationMs == this.durationMs &&
          other.kind == this.kind &&
          other.audioPath == this.audioPath &&
          other.audioBytes == this.audioBytes &&
          other.audioRetained == this.audioRetained &&
          other.asrModelId == this.asrModelId &&
          other.asrLanguage == this.asrLanguage &&
          other.llmModelId == this.llmModelId &&
          other.effectiveSampleRate == this.effectiveSampleRate &&
          other.state == this.state &&
          other.errorMessage == this.errorMessage &&
          other.indexedAt == this.indexedAt &&
          other.summaryPendingSince == this.summaryPendingSince &&
          other.summaryAttempts == this.summaryAttempts &&
          other.summaryShape == this.summaryShape &&
          other.importedFrom == this.importedFrom &&
          other.embeddedAt == this.embeddedAt &&
          other.deletedAt == this.deletedAt);
}

class RecordingsCompanion extends UpdateCompanion<RecordingRow> {
  final Value<int> id;
  final Value<String> uuid;
  final Value<String> title;
  final Value<bool> titleIsAuto;
  final Value<int> startedAt;
  final Value<int?> endedAt;
  final Value<int> durationMs;
  final Value<RecordingKind> kind;
  final Value<String?> audioPath;
  final Value<int?> audioBytes;
  final Value<bool> audioRetained;
  final Value<String> asrModelId;
  final Value<String?> asrLanguage;
  final Value<String?> llmModelId;
  final Value<int> effectiveSampleRate;
  final Value<RecordingLifecycle> state;
  final Value<String?> errorMessage;
  final Value<int?> indexedAt;
  final Value<int?> summaryPendingSince;
  final Value<int> summaryAttempts;
  final Value<SummaryShape?> summaryShape;
  final Value<String?> importedFrom;
  final Value<int?> embeddedAt;
  final Value<int?> deletedAt;
  const RecordingsCompanion({
    this.id = const Value.absent(),
    this.uuid = const Value.absent(),
    this.title = const Value.absent(),
    this.titleIsAuto = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.endedAt = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.kind = const Value.absent(),
    this.audioPath = const Value.absent(),
    this.audioBytes = const Value.absent(),
    this.audioRetained = const Value.absent(),
    this.asrModelId = const Value.absent(),
    this.asrLanguage = const Value.absent(),
    this.llmModelId = const Value.absent(),
    this.effectiveSampleRate = const Value.absent(),
    this.state = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.indexedAt = const Value.absent(),
    this.summaryPendingSince = const Value.absent(),
    this.summaryAttempts = const Value.absent(),
    this.summaryShape = const Value.absent(),
    this.importedFrom = const Value.absent(),
    this.embeddedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
  });
  RecordingsCompanion.insert({
    this.id = const Value.absent(),
    required String uuid,
    required String title,
    this.titleIsAuto = const Value.absent(),
    required int startedAt,
    this.endedAt = const Value.absent(),
    this.durationMs = const Value.absent(),
    required RecordingKind kind,
    this.audioPath = const Value.absent(),
    this.audioBytes = const Value.absent(),
    this.audioRetained = const Value.absent(),
    required String asrModelId,
    this.asrLanguage = const Value.absent(),
    this.llmModelId = const Value.absent(),
    required int effectiveSampleRate,
    required RecordingLifecycle state,
    this.errorMessage = const Value.absent(),
    this.indexedAt = const Value.absent(),
    this.summaryPendingSince = const Value.absent(),
    this.summaryAttempts = const Value.absent(),
    this.summaryShape = const Value.absent(),
    this.importedFrom = const Value.absent(),
    this.embeddedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
  }) : uuid = Value(uuid),
       title = Value(title),
       startedAt = Value(startedAt),
       kind = Value(kind),
       asrModelId = Value(asrModelId),
       effectiveSampleRate = Value(effectiveSampleRate),
       state = Value(state);
  static Insertable<RecordingRow> custom({
    Expression<int>? id,
    Expression<String>? uuid,
    Expression<String>? title,
    Expression<bool>? titleIsAuto,
    Expression<int>? startedAt,
    Expression<int>? endedAt,
    Expression<int>? durationMs,
    Expression<String>? kind,
    Expression<String>? audioPath,
    Expression<int>? audioBytes,
    Expression<bool>? audioRetained,
    Expression<String>? asrModelId,
    Expression<String>? asrLanguage,
    Expression<String>? llmModelId,
    Expression<int>? effectiveSampleRate,
    Expression<String>? state,
    Expression<String>? errorMessage,
    Expression<int>? indexedAt,
    Expression<int>? summaryPendingSince,
    Expression<int>? summaryAttempts,
    Expression<String>? summaryShape,
    Expression<String>? importedFrom,
    Expression<int>? embeddedAt,
    Expression<int>? deletedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (uuid != null) 'uuid': uuid,
      if (title != null) 'title': title,
      if (titleIsAuto != null) 'title_is_auto': titleIsAuto,
      if (startedAt != null) 'started_at': startedAt,
      if (endedAt != null) 'ended_at': endedAt,
      if (durationMs != null) 'duration_ms': durationMs,
      if (kind != null) 'kind': kind,
      if (audioPath != null) 'audio_path': audioPath,
      if (audioBytes != null) 'audio_bytes': audioBytes,
      if (audioRetained != null) 'audio_retained': audioRetained,
      if (asrModelId != null) 'asr_model_id': asrModelId,
      if (asrLanguage != null) 'asr_language': asrLanguage,
      if (llmModelId != null) 'llm_model_id': llmModelId,
      if (effectiveSampleRate != null)
        'effective_sample_rate': effectiveSampleRate,
      if (state != null) 'state': state,
      if (errorMessage != null) 'error_message': errorMessage,
      if (indexedAt != null) 'indexed_at': indexedAt,
      if (summaryPendingSince != null)
        'summary_pending_since': summaryPendingSince,
      if (summaryAttempts != null) 'summary_attempts': summaryAttempts,
      if (summaryShape != null) 'summary_shape': summaryShape,
      if (importedFrom != null) 'imported_from': importedFrom,
      if (embeddedAt != null) 'embedded_at': embeddedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
    });
  }

  RecordingsCompanion copyWith({
    Value<int>? id,
    Value<String>? uuid,
    Value<String>? title,
    Value<bool>? titleIsAuto,
    Value<int>? startedAt,
    Value<int?>? endedAt,
    Value<int>? durationMs,
    Value<RecordingKind>? kind,
    Value<String?>? audioPath,
    Value<int?>? audioBytes,
    Value<bool>? audioRetained,
    Value<String>? asrModelId,
    Value<String?>? asrLanguage,
    Value<String?>? llmModelId,
    Value<int>? effectiveSampleRate,
    Value<RecordingLifecycle>? state,
    Value<String?>? errorMessage,
    Value<int?>? indexedAt,
    Value<int?>? summaryPendingSince,
    Value<int>? summaryAttempts,
    Value<SummaryShape?>? summaryShape,
    Value<String?>? importedFrom,
    Value<int?>? embeddedAt,
    Value<int?>? deletedAt,
  }) {
    return RecordingsCompanion(
      id: id ?? this.id,
      uuid: uuid ?? this.uuid,
      title: title ?? this.title,
      titleIsAuto: titleIsAuto ?? this.titleIsAuto,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      durationMs: durationMs ?? this.durationMs,
      kind: kind ?? this.kind,
      audioPath: audioPath ?? this.audioPath,
      audioBytes: audioBytes ?? this.audioBytes,
      audioRetained: audioRetained ?? this.audioRetained,
      asrModelId: asrModelId ?? this.asrModelId,
      asrLanguage: asrLanguage ?? this.asrLanguage,
      llmModelId: llmModelId ?? this.llmModelId,
      effectiveSampleRate: effectiveSampleRate ?? this.effectiveSampleRate,
      state: state ?? this.state,
      errorMessage: errorMessage ?? this.errorMessage,
      indexedAt: indexedAt ?? this.indexedAt,
      summaryPendingSince: summaryPendingSince ?? this.summaryPendingSince,
      summaryAttempts: summaryAttempts ?? this.summaryAttempts,
      summaryShape: summaryShape ?? this.summaryShape,
      importedFrom: importedFrom ?? this.importedFrom,
      embeddedAt: embeddedAt ?? this.embeddedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (uuid.present) {
      map['uuid'] = Variable<String>(uuid.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (titleIsAuto.present) {
      map['title_is_auto'] = Variable<bool>(titleIsAuto.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<int>(startedAt.value);
    }
    if (endedAt.present) {
      map['ended_at'] = Variable<int>(endedAt.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $RecordingsTable.$converterkind.toSql(kind.value),
      );
    }
    if (audioPath.present) {
      map['audio_path'] = Variable<String>(audioPath.value);
    }
    if (audioBytes.present) {
      map['audio_bytes'] = Variable<int>(audioBytes.value);
    }
    if (audioRetained.present) {
      map['audio_retained'] = Variable<bool>(audioRetained.value);
    }
    if (asrModelId.present) {
      map['asr_model_id'] = Variable<String>(asrModelId.value);
    }
    if (asrLanguage.present) {
      map['asr_language'] = Variable<String>(asrLanguage.value);
    }
    if (llmModelId.present) {
      map['llm_model_id'] = Variable<String>(llmModelId.value);
    }
    if (effectiveSampleRate.present) {
      map['effective_sample_rate'] = Variable<int>(effectiveSampleRate.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(
        $RecordingsTable.$converterstate.toSql(state.value),
      );
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
    }
    if (indexedAt.present) {
      map['indexed_at'] = Variable<int>(indexedAt.value);
    }
    if (summaryPendingSince.present) {
      map['summary_pending_since'] = Variable<int>(summaryPendingSince.value);
    }
    if (summaryAttempts.present) {
      map['summary_attempts'] = Variable<int>(summaryAttempts.value);
    }
    if (summaryShape.present) {
      map['summary_shape'] = Variable<String>(
        $RecordingsTable.$convertersummaryShapen.toSql(summaryShape.value),
      );
    }
    if (importedFrom.present) {
      map['imported_from'] = Variable<String>(importedFrom.value);
    }
    if (embeddedAt.present) {
      map['embedded_at'] = Variable<int>(embeddedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecordingsCompanion(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('title: $title, ')
          ..write('titleIsAuto: $titleIsAuto, ')
          ..write('startedAt: $startedAt, ')
          ..write('endedAt: $endedAt, ')
          ..write('durationMs: $durationMs, ')
          ..write('kind: $kind, ')
          ..write('audioPath: $audioPath, ')
          ..write('audioBytes: $audioBytes, ')
          ..write('audioRetained: $audioRetained, ')
          ..write('asrModelId: $asrModelId, ')
          ..write('asrLanguage: $asrLanguage, ')
          ..write('llmModelId: $llmModelId, ')
          ..write('effectiveSampleRate: $effectiveSampleRate, ')
          ..write('state: $state, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('indexedAt: $indexedAt, ')
          ..write('summaryPendingSince: $summaryPendingSince, ')
          ..write('summaryAttempts: $summaryAttempts, ')
          ..write('summaryShape: $summaryShape, ')
          ..write('importedFrom: $importedFrom, ')
          ..write('embeddedAt: $embeddedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }
}

class $SpeakersTable extends Speakers
    with TableInfo<$SpeakersTable, SpeakerRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SpeakersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _uuidMeta = const VerificationMeta('uuid');
  @override
  late final GeneratedColumn<String> uuid = GeneratedColumn<String>(
    'uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isSelfMeta = const VerificationMeta('isSelf');
  @override
  late final GeneratedColumn<bool> isSelf = GeneratedColumn<bool>(
    'is_self',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_self" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _updateCountMeta = const VerificationMeta(
    'updateCount',
  );
  @override
  late final GeneratedColumn<int> updateCount = GeneratedColumn<int>(
    'update_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _embeddingMeta = const VerificationMeta(
    'embedding',
  );
  @override
  late final GeneratedColumn<Uint8List> embedding = GeneratedColumn<Uint8List>(
    'embedding',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _embeddingDimMeta = const VerificationMeta(
    'embeddingDim',
  );
  @override
  late final GeneratedColumn<int> embeddingDim = GeneratedColumn<int>(
    'embedding_dim',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _embeddingModelIdMeta = const VerificationMeta(
    'embeddingModelId',
  );
  @override
  late final GeneratedColumn<String> embeddingModelId = GeneratedColumn<String>(
    'embedding_model_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSeenAtMeta = const VerificationMeta(
    'lastSeenAt',
  );
  @override
  late final GeneratedColumn<int> lastSeenAt = GeneratedColumn<int>(
    'last_seen_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    uuid,
    displayName,
    isSelf,
    updateCount,
    embedding,
    embeddingDim,
    embeddingModelId,
    createdAt,
    lastSeenAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'speakers';
  @override
  VerificationContext validateIntegrity(
    Insertable<SpeakerRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('uuid')) {
      context.handle(
        _uuidMeta,
        uuid.isAcceptableOrUnknown(data['uuid']!, _uuidMeta),
      );
    } else if (isInserting) {
      context.missing(_uuidMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    }
    if (data.containsKey('is_self')) {
      context.handle(
        _isSelfMeta,
        isSelf.isAcceptableOrUnknown(data['is_self']!, _isSelfMeta),
      );
    }
    if (data.containsKey('update_count')) {
      context.handle(
        _updateCountMeta,
        updateCount.isAcceptableOrUnknown(
          data['update_count']!,
          _updateCountMeta,
        ),
      );
    }
    if (data.containsKey('embedding')) {
      context.handle(
        _embeddingMeta,
        embedding.isAcceptableOrUnknown(data['embedding']!, _embeddingMeta),
      );
    } else if (isInserting) {
      context.missing(_embeddingMeta);
    }
    if (data.containsKey('embedding_dim')) {
      context.handle(
        _embeddingDimMeta,
        embeddingDim.isAcceptableOrUnknown(
          data['embedding_dim']!,
          _embeddingDimMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_embeddingDimMeta);
    }
    if (data.containsKey('embedding_model_id')) {
      context.handle(
        _embeddingModelIdMeta,
        embeddingModelId.isAcceptableOrUnknown(
          data['embedding_model_id']!,
          _embeddingModelIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_embeddingModelIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('last_seen_at')) {
      context.handle(
        _lastSeenAtMeta,
        lastSeenAt.isAcceptableOrUnknown(
          data['last_seen_at']!,
          _lastSeenAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastSeenAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SpeakerRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SpeakerRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      uuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uuid'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      ),
      isSelf: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_self'],
      )!,
      updateCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}update_count'],
      )!,
      embedding: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}embedding'],
      )!,
      embeddingDim: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}embedding_dim'],
      )!,
      embeddingModelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}embedding_model_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      lastSeenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_seen_at'],
      )!,
    );
  }

  @override
  $SpeakersTable createAlias(String alias) {
    return $SpeakersTable(attachedDatabase, alias);
  }
}

class SpeakerRow extends DataClass implements Insertable<SpeakerRow> {
  final int id;
  final String uuid;

  /// Null until the resolver enrols one or the user types one. The UI treats a
  /// generated `Recognized Voice N` differently from a name a person chose.
  final String? displayName;

  /// The device's owner. Reserved for the "Me" attribution; nothing sets it
  /// yet, and guessing which voice is the user's from audio alone is not
  /// something this app should do silently.
  final bool isSelf;

  /// How many segments have been folded into [embedding]. Weights the running
  /// average so an established voice is not dragged by one noisy sample.
  final int updateCount;

  /// Raw little-endian float32 — 768 bytes for 192 dimensions, where JSON
  /// would be several kilobytes and unusable at scale (decision D3).
  ///
  /// Empty when every recording it was learned from has been purged and lines
  /// elsewhere still carry the name. An empty one matches nobody.
  final Uint8List embedding;
  final int embeddingDim;

  /// Which model produced [embedding]. See the class comment.
  final String embeddingModelId;
  final int createdAt;
  final int lastSeenAt;
  const SpeakerRow({
    required this.id,
    required this.uuid,
    this.displayName,
    required this.isSelf,
    required this.updateCount,
    required this.embedding,
    required this.embeddingDim,
    required this.embeddingModelId,
    required this.createdAt,
    required this.lastSeenAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['uuid'] = Variable<String>(uuid);
    if (!nullToAbsent || displayName != null) {
      map['display_name'] = Variable<String>(displayName);
    }
    map['is_self'] = Variable<bool>(isSelf);
    map['update_count'] = Variable<int>(updateCount);
    map['embedding'] = Variable<Uint8List>(embedding);
    map['embedding_dim'] = Variable<int>(embeddingDim);
    map['embedding_model_id'] = Variable<String>(embeddingModelId);
    map['created_at'] = Variable<int>(createdAt);
    map['last_seen_at'] = Variable<int>(lastSeenAt);
    return map;
  }

  SpeakersCompanion toCompanion(bool nullToAbsent) {
    return SpeakersCompanion(
      id: Value(id),
      uuid: Value(uuid),
      displayName: displayName == null && nullToAbsent
          ? const Value.absent()
          : Value(displayName),
      isSelf: Value(isSelf),
      updateCount: Value(updateCount),
      embedding: Value(embedding),
      embeddingDim: Value(embeddingDim),
      embeddingModelId: Value(embeddingModelId),
      createdAt: Value(createdAt),
      lastSeenAt: Value(lastSeenAt),
    );
  }

  factory SpeakerRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SpeakerRow(
      id: serializer.fromJson<int>(json['id']),
      uuid: serializer.fromJson<String>(json['uuid']),
      displayName: serializer.fromJson<String?>(json['displayName']),
      isSelf: serializer.fromJson<bool>(json['isSelf']),
      updateCount: serializer.fromJson<int>(json['updateCount']),
      embedding: serializer.fromJson<Uint8List>(json['embedding']),
      embeddingDim: serializer.fromJson<int>(json['embeddingDim']),
      embeddingModelId: serializer.fromJson<String>(json['embeddingModelId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      lastSeenAt: serializer.fromJson<int>(json['lastSeenAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'uuid': serializer.toJson<String>(uuid),
      'displayName': serializer.toJson<String?>(displayName),
      'isSelf': serializer.toJson<bool>(isSelf),
      'updateCount': serializer.toJson<int>(updateCount),
      'embedding': serializer.toJson<Uint8List>(embedding),
      'embeddingDim': serializer.toJson<int>(embeddingDim),
      'embeddingModelId': serializer.toJson<String>(embeddingModelId),
      'createdAt': serializer.toJson<int>(createdAt),
      'lastSeenAt': serializer.toJson<int>(lastSeenAt),
    };
  }

  SpeakerRow copyWith({
    int? id,
    String? uuid,
    Value<String?> displayName = const Value.absent(),
    bool? isSelf,
    int? updateCount,
    Uint8List? embedding,
    int? embeddingDim,
    String? embeddingModelId,
    int? createdAt,
    int? lastSeenAt,
  }) => SpeakerRow(
    id: id ?? this.id,
    uuid: uuid ?? this.uuid,
    displayName: displayName.present ? displayName.value : this.displayName,
    isSelf: isSelf ?? this.isSelf,
    updateCount: updateCount ?? this.updateCount,
    embedding: embedding ?? this.embedding,
    embeddingDim: embeddingDim ?? this.embeddingDim,
    embeddingModelId: embeddingModelId ?? this.embeddingModelId,
    createdAt: createdAt ?? this.createdAt,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
  );
  SpeakerRow copyWithCompanion(SpeakersCompanion data) {
    return SpeakerRow(
      id: data.id.present ? data.id.value : this.id,
      uuid: data.uuid.present ? data.uuid.value : this.uuid,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      isSelf: data.isSelf.present ? data.isSelf.value : this.isSelf,
      updateCount: data.updateCount.present
          ? data.updateCount.value
          : this.updateCount,
      embedding: data.embedding.present ? data.embedding.value : this.embedding,
      embeddingDim: data.embeddingDim.present
          ? data.embeddingDim.value
          : this.embeddingDim,
      embeddingModelId: data.embeddingModelId.present
          ? data.embeddingModelId.value
          : this.embeddingModelId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      lastSeenAt: data.lastSeenAt.present
          ? data.lastSeenAt.value
          : this.lastSeenAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SpeakerRow(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('displayName: $displayName, ')
          ..write('isSelf: $isSelf, ')
          ..write('updateCount: $updateCount, ')
          ..write('embedding: $embedding, ')
          ..write('embeddingDim: $embeddingDim, ')
          ..write('embeddingModelId: $embeddingModelId, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastSeenAt: $lastSeenAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    uuid,
    displayName,
    isSelf,
    updateCount,
    $driftBlobEquality.hash(embedding),
    embeddingDim,
    embeddingModelId,
    createdAt,
    lastSeenAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SpeakerRow &&
          other.id == this.id &&
          other.uuid == this.uuid &&
          other.displayName == this.displayName &&
          other.isSelf == this.isSelf &&
          other.updateCount == this.updateCount &&
          $driftBlobEquality.equals(other.embedding, this.embedding) &&
          other.embeddingDim == this.embeddingDim &&
          other.embeddingModelId == this.embeddingModelId &&
          other.createdAt == this.createdAt &&
          other.lastSeenAt == this.lastSeenAt);
}

class SpeakersCompanion extends UpdateCompanion<SpeakerRow> {
  final Value<int> id;
  final Value<String> uuid;
  final Value<String?> displayName;
  final Value<bool> isSelf;
  final Value<int> updateCount;
  final Value<Uint8List> embedding;
  final Value<int> embeddingDim;
  final Value<String> embeddingModelId;
  final Value<int> createdAt;
  final Value<int> lastSeenAt;
  const SpeakersCompanion({
    this.id = const Value.absent(),
    this.uuid = const Value.absent(),
    this.displayName = const Value.absent(),
    this.isSelf = const Value.absent(),
    this.updateCount = const Value.absent(),
    this.embedding = const Value.absent(),
    this.embeddingDim = const Value.absent(),
    this.embeddingModelId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.lastSeenAt = const Value.absent(),
  });
  SpeakersCompanion.insert({
    this.id = const Value.absent(),
    required String uuid,
    this.displayName = const Value.absent(),
    this.isSelf = const Value.absent(),
    this.updateCount = const Value.absent(),
    required Uint8List embedding,
    required int embeddingDim,
    required String embeddingModelId,
    required int createdAt,
    required int lastSeenAt,
  }) : uuid = Value(uuid),
       embedding = Value(embedding),
       embeddingDim = Value(embeddingDim),
       embeddingModelId = Value(embeddingModelId),
       createdAt = Value(createdAt),
       lastSeenAt = Value(lastSeenAt);
  static Insertable<SpeakerRow> custom({
    Expression<int>? id,
    Expression<String>? uuid,
    Expression<String>? displayName,
    Expression<bool>? isSelf,
    Expression<int>? updateCount,
    Expression<Uint8List>? embedding,
    Expression<int>? embeddingDim,
    Expression<String>? embeddingModelId,
    Expression<int>? createdAt,
    Expression<int>? lastSeenAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (uuid != null) 'uuid': uuid,
      if (displayName != null) 'display_name': displayName,
      if (isSelf != null) 'is_self': isSelf,
      if (updateCount != null) 'update_count': updateCount,
      if (embedding != null) 'embedding': embedding,
      if (embeddingDim != null) 'embedding_dim': embeddingDim,
      if (embeddingModelId != null) 'embedding_model_id': embeddingModelId,
      if (createdAt != null) 'created_at': createdAt,
      if (lastSeenAt != null) 'last_seen_at': lastSeenAt,
    });
  }

  SpeakersCompanion copyWith({
    Value<int>? id,
    Value<String>? uuid,
    Value<String?>? displayName,
    Value<bool>? isSelf,
    Value<int>? updateCount,
    Value<Uint8List>? embedding,
    Value<int>? embeddingDim,
    Value<String>? embeddingModelId,
    Value<int>? createdAt,
    Value<int>? lastSeenAt,
  }) {
    return SpeakersCompanion(
      id: id ?? this.id,
      uuid: uuid ?? this.uuid,
      displayName: displayName ?? this.displayName,
      isSelf: isSelf ?? this.isSelf,
      updateCount: updateCount ?? this.updateCount,
      embedding: embedding ?? this.embedding,
      embeddingDim: embeddingDim ?? this.embeddingDim,
      embeddingModelId: embeddingModelId ?? this.embeddingModelId,
      createdAt: createdAt ?? this.createdAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (uuid.present) {
      map['uuid'] = Variable<String>(uuid.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (isSelf.present) {
      map['is_self'] = Variable<bool>(isSelf.value);
    }
    if (updateCount.present) {
      map['update_count'] = Variable<int>(updateCount.value);
    }
    if (embedding.present) {
      map['embedding'] = Variable<Uint8List>(embedding.value);
    }
    if (embeddingDim.present) {
      map['embedding_dim'] = Variable<int>(embeddingDim.value);
    }
    if (embeddingModelId.present) {
      map['embedding_model_id'] = Variable<String>(embeddingModelId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (lastSeenAt.present) {
      map['last_seen_at'] = Variable<int>(lastSeenAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SpeakersCompanion(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('displayName: $displayName, ')
          ..write('isSelf: $isSelf, ')
          ..write('updateCount: $updateCount, ')
          ..write('embedding: $embedding, ')
          ..write('embeddingDim: $embeddingDim, ')
          ..write('embeddingModelId: $embeddingModelId, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastSeenAt: $lastSeenAt')
          ..write(')'))
        .toString();
  }
}

class $TranscriptSegmentsTable extends TranscriptSegments
    with TableInfo<$TranscriptSegmentsTable, TranscriptSegmentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TranscriptSegmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _recordingIdMeta = const VerificationMeta(
    'recordingId',
  );
  @override
  late final GeneratedColumn<int> recordingId = GeneratedColumn<int>(
    'recording_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES recordings (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _idxMeta = const VerificationMeta('idx');
  @override
  late final GeneratedColumn<int> idx = GeneratedColumn<int>(
    'idx',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _rawTextMeta = const VerificationMeta(
    'rawText',
  );
  @override
  late final GeneratedColumn<String> rawText = GeneratedColumn<String>(
    'raw_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cleanedTextMeta = const VerificationMeta(
    'cleanedText',
  );
  @override
  late final GeneratedColumn<String> cleanedText = GeneratedColumn<String>(
    'cleaned_text',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _speakerIdMeta = const VerificationMeta(
    'speakerId',
  );
  @override
  late final GeneratedColumn<int> speakerId = GeneratedColumn<int>(
    'speaker_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES speakers (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _confidenceMeta = const VerificationMeta(
    'confidence',
  );
  @override
  late final GeneratedColumn<double> confidence = GeneratedColumn<double>(
    'confidence',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _isGapMeta = const VerificationMeta('isGap');
  @override
  late final GeneratedColumn<bool> isGap = GeneratedColumn<bool>(
    'is_gap',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_gap" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  late final GeneratedColumnWithTypeConverter<SegmentSource, String> source =
      GeneratedColumn<String>(
        'source',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<SegmentSource>($TranscriptSegmentsTable.$convertersource);
  @override
  List<GeneratedColumn> get $columns => [
    id,
    recordingId,
    idx,
    startMs,
    endMs,
    rawText,
    cleanedText,
    speakerId,
    confidence,
    isGap,
    source,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'transcript_segments';
  @override
  VerificationContext validateIntegrity(
    Insertable<TranscriptSegmentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('recording_id')) {
      context.handle(
        _recordingIdMeta,
        recordingId.isAcceptableOrUnknown(
          data['recording_id']!,
          _recordingIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_recordingIdMeta);
    }
    if (data.containsKey('idx')) {
      context.handle(
        _idxMeta,
        idx.isAcceptableOrUnknown(data['idx']!, _idxMeta),
      );
    } else if (isInserting) {
      context.missing(_idxMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    if (data.containsKey('raw_text')) {
      context.handle(
        _rawTextMeta,
        rawText.isAcceptableOrUnknown(data['raw_text']!, _rawTextMeta),
      );
    } else if (isInserting) {
      context.missing(_rawTextMeta);
    }
    if (data.containsKey('cleaned_text')) {
      context.handle(
        _cleanedTextMeta,
        cleanedText.isAcceptableOrUnknown(
          data['cleaned_text']!,
          _cleanedTextMeta,
        ),
      );
    }
    if (data.containsKey('speaker_id')) {
      context.handle(
        _speakerIdMeta,
        speakerId.isAcceptableOrUnknown(data['speaker_id']!, _speakerIdMeta),
      );
    }
    if (data.containsKey('confidence')) {
      context.handle(
        _confidenceMeta,
        confidence.isAcceptableOrUnknown(data['confidence']!, _confidenceMeta),
      );
    }
    if (data.containsKey('is_gap')) {
      context.handle(
        _isGapMeta,
        isGap.isAcceptableOrUnknown(data['is_gap']!, _isGapMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TranscriptSegmentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TranscriptSegmentRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      recordingId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recording_id'],
      )!,
      idx: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}idx'],
      )!,
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
      rawText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}raw_text'],
      )!,
      cleanedText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cleaned_text'],
      ),
      speakerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}speaker_id'],
      ),
      confidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}confidence'],
      ),
      isGap: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_gap'],
      )!,
      source: $TranscriptSegmentsTable.$convertersource.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}source'],
        )!,
      ),
    );
  }

  @override
  $TranscriptSegmentsTable createAlias(String alias) {
    return $TranscriptSegmentsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<SegmentSource, String, String> $convertersource =
      const EnumNameConverter<SegmentSource>(SegmentSource.values);
}

class TranscriptSegmentRow extends DataClass
    implements Insertable<TranscriptSegmentRow> {
  final int id;
  final int recordingId;

  /// Position within the recording. Contiguous from zero.
  final int idx;

  /// Offsets from the start of the recording, in milliseconds.
  final int startMs;
  final int endMs;

  /// The recognizer's output, verbatim.
  ///
  /// The SQL column is `raw_text`, renamed from `text` in schema v2. It had to
  /// move: `drift_dev schema steps` derives its Dart member names from the SQL
  /// column name and ignores the `getter_name` its own dump records, so a SQL
  /// column called `text` generates a `text` member that collides with drift's
  /// `Table.text()` builder — and the generated file does not compile. That
  /// makes *every* migration impossible, not just this one, so the name we
  /// control gives way to the one we do not.
  ///
  /// The FTS5 tables in `docs/eng/05-data-layer.md` §3 name the content column;
  /// they are not yet written, and `raw_text` is what they should say.
  final String rawText;

  /// Populated by the cleanup pass in Phase 3. Search prefers it when present.
  final String? cleanedText;

  /// Who the resolver thinks said this, or null.
  ///
  /// `SET NULL` rather than `CASCADE`: deleting a speaker must not delete what
  /// they said. The words were transcribed from audio and are the record; the
  /// attribution is a suggestion layered over them.
  final int? speakerId;
  final double? confidence;
  final bool isGap;
  final SegmentSource source;
  const TranscriptSegmentRow({
    required this.id,
    required this.recordingId,
    required this.idx,
    required this.startMs,
    required this.endMs,
    required this.rawText,
    this.cleanedText,
    this.speakerId,
    this.confidence,
    required this.isGap,
    required this.source,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['recording_id'] = Variable<int>(recordingId);
    map['idx'] = Variable<int>(idx);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    map['raw_text'] = Variable<String>(rawText);
    if (!nullToAbsent || cleanedText != null) {
      map['cleaned_text'] = Variable<String>(cleanedText);
    }
    if (!nullToAbsent || speakerId != null) {
      map['speaker_id'] = Variable<int>(speakerId);
    }
    if (!nullToAbsent || confidence != null) {
      map['confidence'] = Variable<double>(confidence);
    }
    map['is_gap'] = Variable<bool>(isGap);
    {
      map['source'] = Variable<String>(
        $TranscriptSegmentsTable.$convertersource.toSql(source),
      );
    }
    return map;
  }

  TranscriptSegmentsCompanion toCompanion(bool nullToAbsent) {
    return TranscriptSegmentsCompanion(
      id: Value(id),
      recordingId: Value(recordingId),
      idx: Value(idx),
      startMs: Value(startMs),
      endMs: Value(endMs),
      rawText: Value(rawText),
      cleanedText: cleanedText == null && nullToAbsent
          ? const Value.absent()
          : Value(cleanedText),
      speakerId: speakerId == null && nullToAbsent
          ? const Value.absent()
          : Value(speakerId),
      confidence: confidence == null && nullToAbsent
          ? const Value.absent()
          : Value(confidence),
      isGap: Value(isGap),
      source: Value(source),
    );
  }

  factory TranscriptSegmentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TranscriptSegmentRow(
      id: serializer.fromJson<int>(json['id']),
      recordingId: serializer.fromJson<int>(json['recordingId']),
      idx: serializer.fromJson<int>(json['idx']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
      rawText: serializer.fromJson<String>(json['rawText']),
      cleanedText: serializer.fromJson<String?>(json['cleanedText']),
      speakerId: serializer.fromJson<int?>(json['speakerId']),
      confidence: serializer.fromJson<double?>(json['confidence']),
      isGap: serializer.fromJson<bool>(json['isGap']),
      source: $TranscriptSegmentsTable.$convertersource.fromJson(
        serializer.fromJson<String>(json['source']),
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'recordingId': serializer.toJson<int>(recordingId),
      'idx': serializer.toJson<int>(idx),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
      'rawText': serializer.toJson<String>(rawText),
      'cleanedText': serializer.toJson<String?>(cleanedText),
      'speakerId': serializer.toJson<int?>(speakerId),
      'confidence': serializer.toJson<double?>(confidence),
      'isGap': serializer.toJson<bool>(isGap),
      'source': serializer.toJson<String>(
        $TranscriptSegmentsTable.$convertersource.toJson(source),
      ),
    };
  }

  TranscriptSegmentRow copyWith({
    int? id,
    int? recordingId,
    int? idx,
    int? startMs,
    int? endMs,
    String? rawText,
    Value<String?> cleanedText = const Value.absent(),
    Value<int?> speakerId = const Value.absent(),
    Value<double?> confidence = const Value.absent(),
    bool? isGap,
    SegmentSource? source,
  }) => TranscriptSegmentRow(
    id: id ?? this.id,
    recordingId: recordingId ?? this.recordingId,
    idx: idx ?? this.idx,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    rawText: rawText ?? this.rawText,
    cleanedText: cleanedText.present ? cleanedText.value : this.cleanedText,
    speakerId: speakerId.present ? speakerId.value : this.speakerId,
    confidence: confidence.present ? confidence.value : this.confidence,
    isGap: isGap ?? this.isGap,
    source: source ?? this.source,
  );
  TranscriptSegmentRow copyWithCompanion(TranscriptSegmentsCompanion data) {
    return TranscriptSegmentRow(
      id: data.id.present ? data.id.value : this.id,
      recordingId: data.recordingId.present
          ? data.recordingId.value
          : this.recordingId,
      idx: data.idx.present ? data.idx.value : this.idx,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
      rawText: data.rawText.present ? data.rawText.value : this.rawText,
      cleanedText: data.cleanedText.present
          ? data.cleanedText.value
          : this.cleanedText,
      speakerId: data.speakerId.present ? data.speakerId.value : this.speakerId,
      confidence: data.confidence.present
          ? data.confidence.value
          : this.confidence,
      isGap: data.isGap.present ? data.isGap.value : this.isGap,
      source: data.source.present ? data.source.value : this.source,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TranscriptSegmentRow(')
          ..write('id: $id, ')
          ..write('recordingId: $recordingId, ')
          ..write('idx: $idx, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('rawText: $rawText, ')
          ..write('cleanedText: $cleanedText, ')
          ..write('speakerId: $speakerId, ')
          ..write('confidence: $confidence, ')
          ..write('isGap: $isGap, ')
          ..write('source: $source')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    recordingId,
    idx,
    startMs,
    endMs,
    rawText,
    cleanedText,
    speakerId,
    confidence,
    isGap,
    source,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TranscriptSegmentRow &&
          other.id == this.id &&
          other.recordingId == this.recordingId &&
          other.idx == this.idx &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          other.rawText == this.rawText &&
          other.cleanedText == this.cleanedText &&
          other.speakerId == this.speakerId &&
          other.confidence == this.confidence &&
          other.isGap == this.isGap &&
          other.source == this.source);
}

class TranscriptSegmentsCompanion
    extends UpdateCompanion<TranscriptSegmentRow> {
  final Value<int> id;
  final Value<int> recordingId;
  final Value<int> idx;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<String> rawText;
  final Value<String?> cleanedText;
  final Value<int?> speakerId;
  final Value<double?> confidence;
  final Value<bool> isGap;
  final Value<SegmentSource> source;
  const TranscriptSegmentsCompanion({
    this.id = const Value.absent(),
    this.recordingId = const Value.absent(),
    this.idx = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.rawText = const Value.absent(),
    this.cleanedText = const Value.absent(),
    this.speakerId = const Value.absent(),
    this.confidence = const Value.absent(),
    this.isGap = const Value.absent(),
    this.source = const Value.absent(),
  });
  TranscriptSegmentsCompanion.insert({
    this.id = const Value.absent(),
    required int recordingId,
    required int idx,
    required int startMs,
    required int endMs,
    required String rawText,
    this.cleanedText = const Value.absent(),
    this.speakerId = const Value.absent(),
    this.confidence = const Value.absent(),
    this.isGap = const Value.absent(),
    required SegmentSource source,
  }) : recordingId = Value(recordingId),
       idx = Value(idx),
       startMs = Value(startMs),
       endMs = Value(endMs),
       rawText = Value(rawText),
       source = Value(source);
  static Insertable<TranscriptSegmentRow> custom({
    Expression<int>? id,
    Expression<int>? recordingId,
    Expression<int>? idx,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<String>? rawText,
    Expression<String>? cleanedText,
    Expression<int>? speakerId,
    Expression<double>? confidence,
    Expression<bool>? isGap,
    Expression<String>? source,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (recordingId != null) 'recording_id': recordingId,
      if (idx != null) 'idx': idx,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (rawText != null) 'raw_text': rawText,
      if (cleanedText != null) 'cleaned_text': cleanedText,
      if (speakerId != null) 'speaker_id': speakerId,
      if (confidence != null) 'confidence': confidence,
      if (isGap != null) 'is_gap': isGap,
      if (source != null) 'source': source,
    });
  }

  TranscriptSegmentsCompanion copyWith({
    Value<int>? id,
    Value<int>? recordingId,
    Value<int>? idx,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<String>? rawText,
    Value<String?>? cleanedText,
    Value<int?>? speakerId,
    Value<double?>? confidence,
    Value<bool>? isGap,
    Value<SegmentSource>? source,
  }) {
    return TranscriptSegmentsCompanion(
      id: id ?? this.id,
      recordingId: recordingId ?? this.recordingId,
      idx: idx ?? this.idx,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      rawText: rawText ?? this.rawText,
      cleanedText: cleanedText ?? this.cleanedText,
      speakerId: speakerId ?? this.speakerId,
      confidence: confidence ?? this.confidence,
      isGap: isGap ?? this.isGap,
      source: source ?? this.source,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (recordingId.present) {
      map['recording_id'] = Variable<int>(recordingId.value);
    }
    if (idx.present) {
      map['idx'] = Variable<int>(idx.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (rawText.present) {
      map['raw_text'] = Variable<String>(rawText.value);
    }
    if (cleanedText.present) {
      map['cleaned_text'] = Variable<String>(cleanedText.value);
    }
    if (speakerId.present) {
      map['speaker_id'] = Variable<int>(speakerId.value);
    }
    if (confidence.present) {
      map['confidence'] = Variable<double>(confidence.value);
    }
    if (isGap.present) {
      map['is_gap'] = Variable<bool>(isGap.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(
        $TranscriptSegmentsTable.$convertersource.toSql(source.value),
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TranscriptSegmentsCompanion(')
          ..write('id: $id, ')
          ..write('recordingId: $recordingId, ')
          ..write('idx: $idx, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('rawText: $rawText, ')
          ..write('cleanedText: $cleanedText, ')
          ..write('speakerId: $speakerId, ')
          ..write('confidence: $confidence, ')
          ..write('isGap: $isGap, ')
          ..write('source: $source')
          ..write(')'))
        .toString();
  }
}

class $NotesTable extends Notes with TableInfo<$NotesTable, NoteRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $NotesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _uuidMeta = const VerificationMeta('uuid');
  @override
  late final GeneratedColumn<String> uuid = GeneratedColumn<String>(
    'uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _recordingIdMeta = const VerificationMeta(
    'recordingId',
  );
  @override
  late final GeneratedColumn<int> recordingId = GeneratedColumn<int>(
    'recording_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES recordings (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<NoteKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<NoteKind>($NotesTable.$converterkind);
  static const VerificationMeta _generatedByMeta = const VerificationMeta(
    'generatedBy',
  );
  @override
  late final GeneratedColumn<String> generatedBy = GeneratedColumn<String>(
    'generated_by',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _generatedOnMeta = const VerificationMeta(
    'generatedOn',
  );
  @override
  late final GeneratedColumn<String> generatedOn = GeneratedColumn<String>(
    'generated_on',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _generatedAtMeta = const VerificationMeta(
    'generatedAt',
  );
  @override
  late final GeneratedColumn<int> generatedAt = GeneratedColumn<int>(
    'generated_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    uuid,
    recordingId,
    title,
    body,
    kind,
    generatedBy,
    generatedOn,
    generatedAt,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'notes';
  @override
  VerificationContext validateIntegrity(
    Insertable<NoteRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('uuid')) {
      context.handle(
        _uuidMeta,
        uuid.isAcceptableOrUnknown(data['uuid']!, _uuidMeta),
      );
    } else if (isInserting) {
      context.missing(_uuidMeta);
    }
    if (data.containsKey('recording_id')) {
      context.handle(
        _recordingIdMeta,
        recordingId.isAcceptableOrUnknown(
          data['recording_id']!,
          _recordingIdMeta,
        ),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('generated_by')) {
      context.handle(
        _generatedByMeta,
        generatedBy.isAcceptableOrUnknown(
          data['generated_by']!,
          _generatedByMeta,
        ),
      );
    }
    if (data.containsKey('generated_on')) {
      context.handle(
        _generatedOnMeta,
        generatedOn.isAcceptableOrUnknown(
          data['generated_on']!,
          _generatedOnMeta,
        ),
      );
    }
    if (data.containsKey('generated_at')) {
      context.handle(
        _generatedAtMeta,
        generatedAt.isAcceptableOrUnknown(
          data['generated_at']!,
          _generatedAtMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  NoteRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NoteRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      uuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uuid'],
      )!,
      recordingId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recording_id'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      kind: $NotesTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      generatedBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}generated_by'],
      ),
      generatedOn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}generated_on'],
      ),
      generatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}generated_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $NotesTable createAlias(String alias) {
    return $NotesTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<NoteKind, String, String> $converterkind =
      const EnumNameConverter<NoteKind>(NoteKind.values);
}

class NoteRow extends DataClass implements Insertable<NoteRow> {
  final int id;

  /// Stable across export; the integer id is not.
  final String uuid;

  /// Null for a note that belongs to the archive rather than one recording.
  final int? recordingId;
  final String title;
  final String body;
  final NoteKind kind;

  /// The model id that wrote this, or null when a person did.
  final String? generatedBy;

  /// Where [generatedBy] ran when that was not this phone, as answers name it:
  /// `OpenAI`, `192.168.1.20:1234` (`OnlineRoute.recipient`). Null for this
  /// phone, which is what it was for everything written before schema v13, and
  /// for what a person wrote.
  final String? generatedOn;
  final int? generatedAt;
  final int createdAt;
  final int updatedAt;
  const NoteRow({
    required this.id,
    required this.uuid,
    this.recordingId,
    required this.title,
    required this.body,
    required this.kind,
    this.generatedBy,
    this.generatedOn,
    this.generatedAt,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['uuid'] = Variable<String>(uuid);
    if (!nullToAbsent || recordingId != null) {
      map['recording_id'] = Variable<int>(recordingId);
    }
    map['title'] = Variable<String>(title);
    map['body'] = Variable<String>(body);
    {
      map['kind'] = Variable<String>($NotesTable.$converterkind.toSql(kind));
    }
    if (!nullToAbsent || generatedBy != null) {
      map['generated_by'] = Variable<String>(generatedBy);
    }
    if (!nullToAbsent || generatedOn != null) {
      map['generated_on'] = Variable<String>(generatedOn);
    }
    if (!nullToAbsent || generatedAt != null) {
      map['generated_at'] = Variable<int>(generatedAt);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  NotesCompanion toCompanion(bool nullToAbsent) {
    return NotesCompanion(
      id: Value(id),
      uuid: Value(uuid),
      recordingId: recordingId == null && nullToAbsent
          ? const Value.absent()
          : Value(recordingId),
      title: Value(title),
      body: Value(body),
      kind: Value(kind),
      generatedBy: generatedBy == null && nullToAbsent
          ? const Value.absent()
          : Value(generatedBy),
      generatedOn: generatedOn == null && nullToAbsent
          ? const Value.absent()
          : Value(generatedOn),
      generatedAt: generatedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(generatedAt),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory NoteRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NoteRow(
      id: serializer.fromJson<int>(json['id']),
      uuid: serializer.fromJson<String>(json['uuid']),
      recordingId: serializer.fromJson<int?>(json['recordingId']),
      title: serializer.fromJson<String>(json['title']),
      body: serializer.fromJson<String>(json['body']),
      kind: $NotesTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      generatedBy: serializer.fromJson<String?>(json['generatedBy']),
      generatedOn: serializer.fromJson<String?>(json['generatedOn']),
      generatedAt: serializer.fromJson<int?>(json['generatedAt']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'uuid': serializer.toJson<String>(uuid),
      'recordingId': serializer.toJson<int?>(recordingId),
      'title': serializer.toJson<String>(title),
      'body': serializer.toJson<String>(body),
      'kind': serializer.toJson<String>(
        $NotesTable.$converterkind.toJson(kind),
      ),
      'generatedBy': serializer.toJson<String?>(generatedBy),
      'generatedOn': serializer.toJson<String?>(generatedOn),
      'generatedAt': serializer.toJson<int?>(generatedAt),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  NoteRow copyWith({
    int? id,
    String? uuid,
    Value<int?> recordingId = const Value.absent(),
    String? title,
    String? body,
    NoteKind? kind,
    Value<String?> generatedBy = const Value.absent(),
    Value<String?> generatedOn = const Value.absent(),
    Value<int?> generatedAt = const Value.absent(),
    int? createdAt,
    int? updatedAt,
  }) => NoteRow(
    id: id ?? this.id,
    uuid: uuid ?? this.uuid,
    recordingId: recordingId.present ? recordingId.value : this.recordingId,
    title: title ?? this.title,
    body: body ?? this.body,
    kind: kind ?? this.kind,
    generatedBy: generatedBy.present ? generatedBy.value : this.generatedBy,
    generatedOn: generatedOn.present ? generatedOn.value : this.generatedOn,
    generatedAt: generatedAt.present ? generatedAt.value : this.generatedAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  NoteRow copyWithCompanion(NotesCompanion data) {
    return NoteRow(
      id: data.id.present ? data.id.value : this.id,
      uuid: data.uuid.present ? data.uuid.value : this.uuid,
      recordingId: data.recordingId.present
          ? data.recordingId.value
          : this.recordingId,
      title: data.title.present ? data.title.value : this.title,
      body: data.body.present ? data.body.value : this.body,
      kind: data.kind.present ? data.kind.value : this.kind,
      generatedBy: data.generatedBy.present
          ? data.generatedBy.value
          : this.generatedBy,
      generatedOn: data.generatedOn.present
          ? data.generatedOn.value
          : this.generatedOn,
      generatedAt: data.generatedAt.present
          ? data.generatedAt.value
          : this.generatedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('NoteRow(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('recordingId: $recordingId, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('kind: $kind, ')
          ..write('generatedBy: $generatedBy, ')
          ..write('generatedOn: $generatedOn, ')
          ..write('generatedAt: $generatedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    uuid,
    recordingId,
    title,
    body,
    kind,
    generatedBy,
    generatedOn,
    generatedAt,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NoteRow &&
          other.id == this.id &&
          other.uuid == this.uuid &&
          other.recordingId == this.recordingId &&
          other.title == this.title &&
          other.body == this.body &&
          other.kind == this.kind &&
          other.generatedBy == this.generatedBy &&
          other.generatedOn == this.generatedOn &&
          other.generatedAt == this.generatedAt &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class NotesCompanion extends UpdateCompanion<NoteRow> {
  final Value<int> id;
  final Value<String> uuid;
  final Value<int?> recordingId;
  final Value<String> title;
  final Value<String> body;
  final Value<NoteKind> kind;
  final Value<String?> generatedBy;
  final Value<String?> generatedOn;
  final Value<int?> generatedAt;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  const NotesCompanion({
    this.id = const Value.absent(),
    this.uuid = const Value.absent(),
    this.recordingId = const Value.absent(),
    this.title = const Value.absent(),
    this.body = const Value.absent(),
    this.kind = const Value.absent(),
    this.generatedBy = const Value.absent(),
    this.generatedOn = const Value.absent(),
    this.generatedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  NotesCompanion.insert({
    this.id = const Value.absent(),
    required String uuid,
    this.recordingId = const Value.absent(),
    required String title,
    required String body,
    required NoteKind kind,
    this.generatedBy = const Value.absent(),
    this.generatedOn = const Value.absent(),
    this.generatedAt = const Value.absent(),
    required int createdAt,
    required int updatedAt,
  }) : uuid = Value(uuid),
       title = Value(title),
       body = Value(body),
       kind = Value(kind),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<NoteRow> custom({
    Expression<int>? id,
    Expression<String>? uuid,
    Expression<int>? recordingId,
    Expression<String>? title,
    Expression<String>? body,
    Expression<String>? kind,
    Expression<String>? generatedBy,
    Expression<String>? generatedOn,
    Expression<int>? generatedAt,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (uuid != null) 'uuid': uuid,
      if (recordingId != null) 'recording_id': recordingId,
      if (title != null) 'title': title,
      if (body != null) 'body': body,
      if (kind != null) 'kind': kind,
      if (generatedBy != null) 'generated_by': generatedBy,
      if (generatedOn != null) 'generated_on': generatedOn,
      if (generatedAt != null) 'generated_at': generatedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  NotesCompanion copyWith({
    Value<int>? id,
    Value<String>? uuid,
    Value<int?>? recordingId,
    Value<String>? title,
    Value<String>? body,
    Value<NoteKind>? kind,
    Value<String?>? generatedBy,
    Value<String?>? generatedOn,
    Value<int?>? generatedAt,
    Value<int>? createdAt,
    Value<int>? updatedAt,
  }) {
    return NotesCompanion(
      id: id ?? this.id,
      uuid: uuid ?? this.uuid,
      recordingId: recordingId ?? this.recordingId,
      title: title ?? this.title,
      body: body ?? this.body,
      kind: kind ?? this.kind,
      generatedBy: generatedBy ?? this.generatedBy,
      generatedOn: generatedOn ?? this.generatedOn,
      generatedAt: generatedAt ?? this.generatedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (uuid.present) {
      map['uuid'] = Variable<String>(uuid.value);
    }
    if (recordingId.present) {
      map['recording_id'] = Variable<int>(recordingId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $NotesTable.$converterkind.toSql(kind.value),
      );
    }
    if (generatedBy.present) {
      map['generated_by'] = Variable<String>(generatedBy.value);
    }
    if (generatedOn.present) {
      map['generated_on'] = Variable<String>(generatedOn.value);
    }
    if (generatedAt.present) {
      map['generated_at'] = Variable<int>(generatedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('NotesCompanion(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('recordingId: $recordingId, ')
          ..write('title: $title, ')
          ..write('body: $body, ')
          ..write('kind: $kind, ')
          ..write('generatedBy: $generatedBy, ')
          ..write('generatedOn: $generatedOn, ')
          ..write('generatedAt: $generatedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class SegmentContentData extends DataClass {
  final int id;
  final String body;
  const SegmentContentData({required this.id, required this.body});
  factory SegmentContentData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SegmentContentData(
      id: serializer.fromJson<int>(json['id']),
      body: serializer.fromJson<String>(json['body']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'body': serializer.toJson<String>(body),
    };
  }

  SegmentContentData copyWith({int? id, String? body}) =>
      SegmentContentData(id: id ?? this.id, body: body ?? this.body);
  @override
  String toString() {
    return (StringBuffer('SegmentContentData(')
          ..write('id: $id, ')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, body);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SegmentContentData &&
          other.id == this.id &&
          other.body == this.body);
}

class SegmentContent extends ViewInfo<SegmentContent, SegmentContentData>
    implements HasResultSet {
  final String? _alias;
  @override
  final _$AppDatabase attachedDatabase;
  SegmentContent(this.attachedDatabase, [this._alias]);
  @override
  List<GeneratedColumn> get $columns => [id, body];
  @override
  String get aliasedName => _alias ?? entityName;
  @override
  String get entityName => 'segment_content';
  @override
  Map<SqlDialect, String> get createViewStatements => {
    SqlDialect.sqlite:
        'CREATE VIEW segment_content AS SELECT id, coalesce(cleaned_text, raw_text) AS body FROM transcript_segments',
  };
  @override
  SegmentContent get asDslTable => this;
  @override
  SegmentContentData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SegmentContentData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
    );
  }

  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
  );
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
  );
  @override
  SegmentContent createAlias(String alias) {
    return SegmentContent(attachedDatabase, alias);
  }

  @override
  Query? get query => null;
  @override
  Set<String> get readTables => const {
    'transcript_segments',
    'recordings',
    'speakers',
  };
}

class SegmentSearch extends Table
    with
        TableInfo<SegmentSearch, SegmentSearchData>,
        VirtualTableInfo<SegmentSearch, SegmentSearchData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  SegmentSearch(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [body];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'segment_search';
  @override
  VerificationContext validateIntegrity(
    Insertable<SegmentSearchData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => const {};
  @override
  SegmentSearchData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SegmentSearchData(
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      ),
    );
  }

  @override
  SegmentSearch createAlias(String alias) {
    return SegmentSearch(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
  @override
  String get moduleAndArgs =>
      'fts5(body, content = \'segment_content\', content_rowid = \'id\', tokenize = "porter unicode61 remove_diacritics 2")';
}

class SegmentSearchData extends DataClass
    implements Insertable<SegmentSearchData> {
  final String? body;
  const SegmentSearchData({this.body});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (!nullToAbsent || body != null) {
      map['body'] = Variable<String>(body);
    }
    return map;
  }

  SegmentSearchCompanion toCompanion(bool nullToAbsent) {
    return SegmentSearchCompanion(
      body: body == null && nullToAbsent ? const Value.absent() : Value(body),
    );
  }

  factory SegmentSearchData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SegmentSearchData(body: serializer.fromJson<String?>(json['body']));
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'body': serializer.toJson<String?>(body)};
  }

  SegmentSearchData copyWith({Value<String?> body = const Value.absent()}) =>
      SegmentSearchData(body: body.present ? body.value : this.body);
  SegmentSearchData copyWithCompanion(SegmentSearchCompanion data) {
    return SegmentSearchData(
      body: data.body.present ? data.body.value : this.body,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SegmentSearchData(')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => body.hashCode;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SegmentSearchData && other.body == this.body);
}

class SegmentSearchCompanion extends UpdateCompanion<SegmentSearchData> {
  final Value<String?> body;
  final Value<int> rowid;
  const SegmentSearchCompanion({
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SegmentSearchCompanion.insert({
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  static Insertable<SegmentSearchData> custom({
    Expression<String>? body,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (body != null) 'body': body,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SegmentSearchCompanion copyWith({Value<String?>? body, Value<int>? rowid}) {
    return SegmentSearchCompanion(
      body: body ?? this.body,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SegmentSearchCompanion(')
          ..write('body: $body, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class NoteContentData extends DataClass {
  final int id;
  final String body;
  const NoteContentData({required this.id, required this.body});
  factory NoteContentData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NoteContentData(
      id: serializer.fromJson<int>(json['id']),
      body: serializer.fromJson<String>(json['body']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'body': serializer.toJson<String>(body),
    };
  }

  NoteContentData copyWith({int? id, String? body}) =>
      NoteContentData(id: id ?? this.id, body: body ?? this.body);
  @override
  String toString() {
    return (StringBuffer('NoteContentData(')
          ..write('id: $id, ')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, body);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NoteContentData &&
          other.id == this.id &&
          other.body == this.body);
}

class NoteContent extends ViewInfo<NoteContent, NoteContentData>
    implements HasResultSet {
  final String? _alias;
  @override
  final _$AppDatabase attachedDatabase;
  NoteContent(this.attachedDatabase, [this._alias]);
  @override
  List<GeneratedColumn> get $columns => [id, body];
  @override
  String get aliasedName => _alias ?? entityName;
  @override
  String get entityName => 'note_content';
  @override
  Map<SqlDialect, String> get createViewStatements => {
    SqlDialect.sqlite:
        'CREATE VIEW note_content AS SELECT id, title || \' \' || body AS body FROM notes',
  };
  @override
  NoteContent get asDslTable => this;
  @override
  NoteContentData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NoteContentData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
    );
  }

  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
  );
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
  );
  @override
  NoteContent createAlias(String alias) {
    return NoteContent(attachedDatabase, alias);
  }

  @override
  Query? get query => null;
  @override
  Set<String> get readTables => const {'notes', 'recordings'};
}

class NoteSearch extends Table
    with
        TableInfo<NoteSearch, NoteSearchData>,
        VirtualTableInfo<NoteSearch, NoteSearchData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  NoteSearch(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [body];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'note_search';
  @override
  VerificationContext validateIntegrity(
    Insertable<NoteSearchData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => const {};
  @override
  NoteSearchData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return NoteSearchData(
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      ),
    );
  }

  @override
  NoteSearch createAlias(String alias) {
    return NoteSearch(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
  @override
  String get moduleAndArgs =>
      'fts5(body, content = \'note_content\', content_rowid = \'id\', tokenize = "porter unicode61 remove_diacritics 2")';
}

class NoteSearchData extends DataClass implements Insertable<NoteSearchData> {
  final String? body;
  const NoteSearchData({this.body});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (!nullToAbsent || body != null) {
      map['body'] = Variable<String>(body);
    }
    return map;
  }

  NoteSearchCompanion toCompanion(bool nullToAbsent) {
    return NoteSearchCompanion(
      body: body == null && nullToAbsent ? const Value.absent() : Value(body),
    );
  }

  factory NoteSearchData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return NoteSearchData(body: serializer.fromJson<String?>(json['body']));
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'body': serializer.toJson<String?>(body)};
  }

  NoteSearchData copyWith({Value<String?> body = const Value.absent()}) =>
      NoteSearchData(body: body.present ? body.value : this.body);
  NoteSearchData copyWithCompanion(NoteSearchCompanion data) {
    return NoteSearchData(
      body: data.body.present ? data.body.value : this.body,
    );
  }

  @override
  String toString() {
    return (StringBuffer('NoteSearchData(')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => body.hashCode;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NoteSearchData && other.body == this.body);
}

class NoteSearchCompanion extends UpdateCompanion<NoteSearchData> {
  final Value<String?> body;
  final Value<int> rowid;
  const NoteSearchCompanion({
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  NoteSearchCompanion.insert({
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  static Insertable<NoteSearchData> custom({
    Expression<String>? body,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (body != null) 'body': body,
      if (rowid != null) 'rowid': rowid,
    });
  }

  NoteSearchCompanion copyWith({Value<String?>? body, Value<int>? rowid}) {
    return NoteSearchCompanion(
      body: body ?? this.body,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('NoteSearchCompanion(')
          ..write('body: $body, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WikiEntriesTable extends WikiEntries
    with TableInfo<$WikiEntriesTable, WikiEntryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WikiEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _uuidMeta = const VerificationMeta('uuid');
  @override
  late final GeneratedColumn<String> uuid = GeneratedColumn<String>(
    'uuid',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  @override
  late final GeneratedColumnWithTypeConverter<WikiKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<WikiKind>($WikiEntriesTable.$converterkind);
  static const VerificationMeta _canonicalNameMeta = const VerificationMeta(
    'canonicalName',
  );
  @override
  late final GeneratedColumn<String> canonicalName = GeneratedColumn<String>(
    'canonical_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _slugMeta = const VerificationMeta('slug');
  @override
  late final GeneratedColumn<String> slug = GeneratedColumn<String>(
    'slug',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _summaryMeta = const VerificationMeta(
    'summary',
  );
  @override
  late final GeneratedColumn<String> summary = GeneratedColumn<String>(
    'summary',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _speakerIdMeta = const VerificationMeta(
    'speakerId',
  );
  @override
  late final GeneratedColumn<int> speakerId = GeneratedColumn<int>(
    'speaker_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES speakers (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _autoGeneratedMeta = const VerificationMeta(
    'autoGenerated',
  );
  @override
  late final GeneratedColumn<bool> autoGenerated = GeneratedColumn<bool>(
    'auto_generated',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("auto_generated" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _generatedByMeta = const VerificationMeta(
    'generatedBy',
  );
  @override
  late final GeneratedColumn<String> generatedBy = GeneratedColumn<String>(
    'generated_by',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceWatermarkMeta = const VerificationMeta(
    'sourceWatermark',
  );
  @override
  late final GeneratedColumn<int> sourceWatermark = GeneratedColumn<int>(
    'source_watermark',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    uuid,
    kind,
    canonicalName,
    slug,
    summary,
    body,
    speakerId,
    autoGenerated,
    generatedBy,
    sourceWatermark,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'wiki_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<WikiEntryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('uuid')) {
      context.handle(
        _uuidMeta,
        uuid.isAcceptableOrUnknown(data['uuid']!, _uuidMeta),
      );
    } else if (isInserting) {
      context.missing(_uuidMeta);
    }
    if (data.containsKey('canonical_name')) {
      context.handle(
        _canonicalNameMeta,
        canonicalName.isAcceptableOrUnknown(
          data['canonical_name']!,
          _canonicalNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_canonicalNameMeta);
    }
    if (data.containsKey('slug')) {
      context.handle(
        _slugMeta,
        slug.isAcceptableOrUnknown(data['slug']!, _slugMeta),
      );
    } else if (isInserting) {
      context.missing(_slugMeta);
    }
    if (data.containsKey('summary')) {
      context.handle(
        _summaryMeta,
        summary.isAcceptableOrUnknown(data['summary']!, _summaryMeta),
      );
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    if (data.containsKey('speaker_id')) {
      context.handle(
        _speakerIdMeta,
        speakerId.isAcceptableOrUnknown(data['speaker_id']!, _speakerIdMeta),
      );
    }
    if (data.containsKey('auto_generated')) {
      context.handle(
        _autoGeneratedMeta,
        autoGenerated.isAcceptableOrUnknown(
          data['auto_generated']!,
          _autoGeneratedMeta,
        ),
      );
    }
    if (data.containsKey('generated_by')) {
      context.handle(
        _generatedByMeta,
        generatedBy.isAcceptableOrUnknown(
          data['generated_by']!,
          _generatedByMeta,
        ),
      );
    }
    if (data.containsKey('source_watermark')) {
      context.handle(
        _sourceWatermarkMeta,
        sourceWatermark.isAcceptableOrUnknown(
          data['source_watermark']!,
          _sourceWatermarkMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WikiEntryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WikiEntryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      uuid: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uuid'],
      )!,
      kind: $WikiEntriesTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      canonicalName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}canonical_name'],
      )!,
      slug: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}slug'],
      )!,
      summary: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}summary'],
      ),
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      speakerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}speaker_id'],
      ),
      autoGenerated: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}auto_generated'],
      )!,
      generatedBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}generated_by'],
      ),
      sourceWatermark: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}source_watermark'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $WikiEntriesTable createAlias(String alias) {
    return $WikiEntriesTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<WikiKind, String, String> $converterkind =
      const EnumNameConverter<WikiKind>(WikiKind.values);
}

class WikiEntryRow extends DataClass implements Insertable<WikiEntryRow> {
  final int id;

  /// Stable across export; the integer id is not.
  final String uuid;
  final WikiKind kind;

  /// The name as it should be read.
  final String canonicalName;

  /// The path segment in `/wiki/<kind>/<slug>.md`.
  ///
  /// Stored rather than derived so a rename cannot silently move the entry's
  /// address out from under a citation the agent has already emitted. Unique
  /// per kind — two projects may not share a slug, a project and a person may.
  final String slug;

  /// One or two sentences. What `list_dir` shows without opening the entry.
  final String? summary;

  /// The long form, markdown. This is what `wiki_search` indexes.
  final String body;

  /// Set on a `person` entry the resolver has tied to a known voice.
  ///
  /// `SET NULL` for the reason `transcript_segments.speakerId` uses it:
  /// deleting a voice profile must not delete what was written about the
  /// person. The profile is a suggestion; the entry is a record.
  final int? speakerId;

  /// False once a person has edited it. Guards the Phase 5 regenerator against
  /// overwriting hand-written text.
  final bool autoGenerated;

  /// The model id that wrote [body], or null when a person did.
  final String? generatedBy;

  /// Newest `recordings.id` folded into [body]. See the class comment.
  final int? sourceWatermark;
  final int createdAt;
  final int updatedAt;
  const WikiEntryRow({
    required this.id,
    required this.uuid,
    required this.kind,
    required this.canonicalName,
    required this.slug,
    this.summary,
    required this.body,
    this.speakerId,
    required this.autoGenerated,
    this.generatedBy,
    this.sourceWatermark,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['uuid'] = Variable<String>(uuid);
    {
      map['kind'] = Variable<String>(
        $WikiEntriesTable.$converterkind.toSql(kind),
      );
    }
    map['canonical_name'] = Variable<String>(canonicalName);
    map['slug'] = Variable<String>(slug);
    if (!nullToAbsent || summary != null) {
      map['summary'] = Variable<String>(summary);
    }
    map['body'] = Variable<String>(body);
    if (!nullToAbsent || speakerId != null) {
      map['speaker_id'] = Variable<int>(speakerId);
    }
    map['auto_generated'] = Variable<bool>(autoGenerated);
    if (!nullToAbsent || generatedBy != null) {
      map['generated_by'] = Variable<String>(generatedBy);
    }
    if (!nullToAbsent || sourceWatermark != null) {
      map['source_watermark'] = Variable<int>(sourceWatermark);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  WikiEntriesCompanion toCompanion(bool nullToAbsent) {
    return WikiEntriesCompanion(
      id: Value(id),
      uuid: Value(uuid),
      kind: Value(kind),
      canonicalName: Value(canonicalName),
      slug: Value(slug),
      summary: summary == null && nullToAbsent
          ? const Value.absent()
          : Value(summary),
      body: Value(body),
      speakerId: speakerId == null && nullToAbsent
          ? const Value.absent()
          : Value(speakerId),
      autoGenerated: Value(autoGenerated),
      generatedBy: generatedBy == null && nullToAbsent
          ? const Value.absent()
          : Value(generatedBy),
      sourceWatermark: sourceWatermark == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceWatermark),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory WikiEntryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WikiEntryRow(
      id: serializer.fromJson<int>(json['id']),
      uuid: serializer.fromJson<String>(json['uuid']),
      kind: $WikiEntriesTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      canonicalName: serializer.fromJson<String>(json['canonicalName']),
      slug: serializer.fromJson<String>(json['slug']),
      summary: serializer.fromJson<String?>(json['summary']),
      body: serializer.fromJson<String>(json['body']),
      speakerId: serializer.fromJson<int?>(json['speakerId']),
      autoGenerated: serializer.fromJson<bool>(json['autoGenerated']),
      generatedBy: serializer.fromJson<String?>(json['generatedBy']),
      sourceWatermark: serializer.fromJson<int?>(json['sourceWatermark']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'uuid': serializer.toJson<String>(uuid),
      'kind': serializer.toJson<String>(
        $WikiEntriesTable.$converterkind.toJson(kind),
      ),
      'canonicalName': serializer.toJson<String>(canonicalName),
      'slug': serializer.toJson<String>(slug),
      'summary': serializer.toJson<String?>(summary),
      'body': serializer.toJson<String>(body),
      'speakerId': serializer.toJson<int?>(speakerId),
      'autoGenerated': serializer.toJson<bool>(autoGenerated),
      'generatedBy': serializer.toJson<String?>(generatedBy),
      'sourceWatermark': serializer.toJson<int?>(sourceWatermark),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  WikiEntryRow copyWith({
    int? id,
    String? uuid,
    WikiKind? kind,
    String? canonicalName,
    String? slug,
    Value<String?> summary = const Value.absent(),
    String? body,
    Value<int?> speakerId = const Value.absent(),
    bool? autoGenerated,
    Value<String?> generatedBy = const Value.absent(),
    Value<int?> sourceWatermark = const Value.absent(),
    int? createdAt,
    int? updatedAt,
  }) => WikiEntryRow(
    id: id ?? this.id,
    uuid: uuid ?? this.uuid,
    kind: kind ?? this.kind,
    canonicalName: canonicalName ?? this.canonicalName,
    slug: slug ?? this.slug,
    summary: summary.present ? summary.value : this.summary,
    body: body ?? this.body,
    speakerId: speakerId.present ? speakerId.value : this.speakerId,
    autoGenerated: autoGenerated ?? this.autoGenerated,
    generatedBy: generatedBy.present ? generatedBy.value : this.generatedBy,
    sourceWatermark: sourceWatermark.present
        ? sourceWatermark.value
        : this.sourceWatermark,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  WikiEntryRow copyWithCompanion(WikiEntriesCompanion data) {
    return WikiEntryRow(
      id: data.id.present ? data.id.value : this.id,
      uuid: data.uuid.present ? data.uuid.value : this.uuid,
      kind: data.kind.present ? data.kind.value : this.kind,
      canonicalName: data.canonicalName.present
          ? data.canonicalName.value
          : this.canonicalName,
      slug: data.slug.present ? data.slug.value : this.slug,
      summary: data.summary.present ? data.summary.value : this.summary,
      body: data.body.present ? data.body.value : this.body,
      speakerId: data.speakerId.present ? data.speakerId.value : this.speakerId,
      autoGenerated: data.autoGenerated.present
          ? data.autoGenerated.value
          : this.autoGenerated,
      generatedBy: data.generatedBy.present
          ? data.generatedBy.value
          : this.generatedBy,
      sourceWatermark: data.sourceWatermark.present
          ? data.sourceWatermark.value
          : this.sourceWatermark,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WikiEntryRow(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('kind: $kind, ')
          ..write('canonicalName: $canonicalName, ')
          ..write('slug: $slug, ')
          ..write('summary: $summary, ')
          ..write('body: $body, ')
          ..write('speakerId: $speakerId, ')
          ..write('autoGenerated: $autoGenerated, ')
          ..write('generatedBy: $generatedBy, ')
          ..write('sourceWatermark: $sourceWatermark, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    uuid,
    kind,
    canonicalName,
    slug,
    summary,
    body,
    speakerId,
    autoGenerated,
    generatedBy,
    sourceWatermark,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WikiEntryRow &&
          other.id == this.id &&
          other.uuid == this.uuid &&
          other.kind == this.kind &&
          other.canonicalName == this.canonicalName &&
          other.slug == this.slug &&
          other.summary == this.summary &&
          other.body == this.body &&
          other.speakerId == this.speakerId &&
          other.autoGenerated == this.autoGenerated &&
          other.generatedBy == this.generatedBy &&
          other.sourceWatermark == this.sourceWatermark &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class WikiEntriesCompanion extends UpdateCompanion<WikiEntryRow> {
  final Value<int> id;
  final Value<String> uuid;
  final Value<WikiKind> kind;
  final Value<String> canonicalName;
  final Value<String> slug;
  final Value<String?> summary;
  final Value<String> body;
  final Value<int?> speakerId;
  final Value<bool> autoGenerated;
  final Value<String?> generatedBy;
  final Value<int?> sourceWatermark;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  const WikiEntriesCompanion({
    this.id = const Value.absent(),
    this.uuid = const Value.absent(),
    this.kind = const Value.absent(),
    this.canonicalName = const Value.absent(),
    this.slug = const Value.absent(),
    this.summary = const Value.absent(),
    this.body = const Value.absent(),
    this.speakerId = const Value.absent(),
    this.autoGenerated = const Value.absent(),
    this.generatedBy = const Value.absent(),
    this.sourceWatermark = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  WikiEntriesCompanion.insert({
    this.id = const Value.absent(),
    required String uuid,
    required WikiKind kind,
    required String canonicalName,
    required String slug,
    this.summary = const Value.absent(),
    this.body = const Value.absent(),
    this.speakerId = const Value.absent(),
    this.autoGenerated = const Value.absent(),
    this.generatedBy = const Value.absent(),
    this.sourceWatermark = const Value.absent(),
    required int createdAt,
    required int updatedAt,
  }) : uuid = Value(uuid),
       kind = Value(kind),
       canonicalName = Value(canonicalName),
       slug = Value(slug),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<WikiEntryRow> custom({
    Expression<int>? id,
    Expression<String>? uuid,
    Expression<String>? kind,
    Expression<String>? canonicalName,
    Expression<String>? slug,
    Expression<String>? summary,
    Expression<String>? body,
    Expression<int>? speakerId,
    Expression<bool>? autoGenerated,
    Expression<String>? generatedBy,
    Expression<int>? sourceWatermark,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (uuid != null) 'uuid': uuid,
      if (kind != null) 'kind': kind,
      if (canonicalName != null) 'canonical_name': canonicalName,
      if (slug != null) 'slug': slug,
      if (summary != null) 'summary': summary,
      if (body != null) 'body': body,
      if (speakerId != null) 'speaker_id': speakerId,
      if (autoGenerated != null) 'auto_generated': autoGenerated,
      if (generatedBy != null) 'generated_by': generatedBy,
      if (sourceWatermark != null) 'source_watermark': sourceWatermark,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  WikiEntriesCompanion copyWith({
    Value<int>? id,
    Value<String>? uuid,
    Value<WikiKind>? kind,
    Value<String>? canonicalName,
    Value<String>? slug,
    Value<String?>? summary,
    Value<String>? body,
    Value<int?>? speakerId,
    Value<bool>? autoGenerated,
    Value<String?>? generatedBy,
    Value<int?>? sourceWatermark,
    Value<int>? createdAt,
    Value<int>? updatedAt,
  }) {
    return WikiEntriesCompanion(
      id: id ?? this.id,
      uuid: uuid ?? this.uuid,
      kind: kind ?? this.kind,
      canonicalName: canonicalName ?? this.canonicalName,
      slug: slug ?? this.slug,
      summary: summary ?? this.summary,
      body: body ?? this.body,
      speakerId: speakerId ?? this.speakerId,
      autoGenerated: autoGenerated ?? this.autoGenerated,
      generatedBy: generatedBy ?? this.generatedBy,
      sourceWatermark: sourceWatermark ?? this.sourceWatermark,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (uuid.present) {
      map['uuid'] = Variable<String>(uuid.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $WikiEntriesTable.$converterkind.toSql(kind.value),
      );
    }
    if (canonicalName.present) {
      map['canonical_name'] = Variable<String>(canonicalName.value);
    }
    if (slug.present) {
      map['slug'] = Variable<String>(slug.value);
    }
    if (summary.present) {
      map['summary'] = Variable<String>(summary.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (speakerId.present) {
      map['speaker_id'] = Variable<int>(speakerId.value);
    }
    if (autoGenerated.present) {
      map['auto_generated'] = Variable<bool>(autoGenerated.value);
    }
    if (generatedBy.present) {
      map['generated_by'] = Variable<String>(generatedBy.value);
    }
    if (sourceWatermark.present) {
      map['source_watermark'] = Variable<int>(sourceWatermark.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WikiEntriesCompanion(')
          ..write('id: $id, ')
          ..write('uuid: $uuid, ')
          ..write('kind: $kind, ')
          ..write('canonicalName: $canonicalName, ')
          ..write('slug: $slug, ')
          ..write('summary: $summary, ')
          ..write('body: $body, ')
          ..write('speakerId: $speakerId, ')
          ..write('autoGenerated: $autoGenerated, ')
          ..write('generatedBy: $generatedBy, ')
          ..write('sourceWatermark: $sourceWatermark, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class WikiContentData extends DataClass {
  final int id;
  final String body;
  const WikiContentData({required this.id, required this.body});
  factory WikiContentData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WikiContentData(
      id: serializer.fromJson<int>(json['id']),
      body: serializer.fromJson<String>(json['body']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'body': serializer.toJson<String>(body),
    };
  }

  WikiContentData copyWith({int? id, String? body}) =>
      WikiContentData(id: id ?? this.id, body: body ?? this.body);
  @override
  String toString() {
    return (StringBuffer('WikiContentData(')
          ..write('id: $id, ')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, body);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WikiContentData &&
          other.id == this.id &&
          other.body == this.body);
}

class WikiContent extends ViewInfo<WikiContent, WikiContentData>
    implements HasResultSet {
  final String? _alias;
  @override
  final _$AppDatabase attachedDatabase;
  WikiContent(this.attachedDatabase, [this._alias]);
  @override
  List<GeneratedColumn> get $columns => [id, body];
  @override
  String get aliasedName => _alias ?? entityName;
  @override
  String get entityName => 'wiki_content';
  @override
  Map<SqlDialect, String> get createViewStatements => {
    SqlDialect.sqlite:
        'CREATE VIEW wiki_content AS SELECT id, canonical_name || \' \' || coalesce(summary, \'\') || \' \' || body AS body FROM wiki_entries',
  };
  @override
  WikiContent get asDslTable => this;
  @override
  WikiContentData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WikiContentData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
    );
  }

  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
  );
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
  );
  @override
  WikiContent createAlias(String alias) {
    return WikiContent(attachedDatabase, alias);
  }

  @override
  Query? get query => null;
  @override
  Set<String> get readTables => const {'wiki_entries', 'speakers'};
}

class WikiSearch extends Table
    with
        TableInfo<WikiSearch, WikiSearchData>,
        VirtualTableInfo<WikiSearch, WikiSearchData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  WikiSearch(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [body];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'wiki_search';
  @override
  VerificationContext validateIntegrity(
    Insertable<WikiSearchData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => const {};
  @override
  WikiSearchData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WikiSearchData(
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      ),
    );
  }

  @override
  WikiSearch createAlias(String alias) {
    return WikiSearch(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
  @override
  String get moduleAndArgs =>
      'fts5(body, content = \'wiki_content\', content_rowid = \'id\', tokenize = "porter unicode61 remove_diacritics 2")';
}

class WikiSearchData extends DataClass implements Insertable<WikiSearchData> {
  final String? body;
  const WikiSearchData({this.body});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (!nullToAbsent || body != null) {
      map['body'] = Variable<String>(body);
    }
    return map;
  }

  WikiSearchCompanion toCompanion(bool nullToAbsent) {
    return WikiSearchCompanion(
      body: body == null && nullToAbsent ? const Value.absent() : Value(body),
    );
  }

  factory WikiSearchData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WikiSearchData(body: serializer.fromJson<String?>(json['body']));
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'body': serializer.toJson<String?>(body)};
  }

  WikiSearchData copyWith({Value<String?> body = const Value.absent()}) =>
      WikiSearchData(body: body.present ? body.value : this.body);
  WikiSearchData copyWithCompanion(WikiSearchCompanion data) {
    return WikiSearchData(
      body: data.body.present ? data.body.value : this.body,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WikiSearchData(')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => body.hashCode;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WikiSearchData && other.body == this.body);
}

class WikiSearchCompanion extends UpdateCompanion<WikiSearchData> {
  final Value<String?> body;
  final Value<int> rowid;
  const WikiSearchCompanion({
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WikiSearchCompanion.insert({
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  static Insertable<WikiSearchData> custom({
    Expression<String>? body,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (body != null) 'body': body,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WikiSearchCompanion copyWith({Value<String?>? body, Value<int>? rowid}) {
    return WikiSearchCompanion(
      body: body ?? this.body,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WikiSearchCompanion(')
          ..write('body: $body, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class AliasSearch extends Table
    with
        TableInfo<AliasSearch, AliasSearchData>,
        VirtualTableInfo<AliasSearch, AliasSearchData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  AliasSearch(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _aliasMeta = const VerificationMeta('alias');
  late final GeneratedColumn<String> alias = GeneratedColumn<String>(
    'alias',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    $customConstraints: '',
  );
  @override
  List<GeneratedColumn> get $columns => [alias];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'alias_search';
  @override
  VerificationContext validateIntegrity(
    Insertable<AliasSearchData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('alias')) {
      context.handle(
        _aliasMeta,
        alias.isAcceptableOrUnknown(data['alias']!, _aliasMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => const {};
  @override
  AliasSearchData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AliasSearchData(
      alias: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}alias'],
      ),
    );
  }

  @override
  AliasSearch createAlias(String alias) {
    return AliasSearch(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
  @override
  String get moduleAndArgs =>
      'fts5(alias, content = \'wiki_aliases\', content_rowid = \'id\', tokenize = "porter unicode61 remove_diacritics 2")';
}

class AliasSearchData extends DataClass implements Insertable<AliasSearchData> {
  final String? alias;
  const AliasSearchData({this.alias});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (!nullToAbsent || alias != null) {
      map['alias'] = Variable<String>(alias);
    }
    return map;
  }

  AliasSearchCompanion toCompanion(bool nullToAbsent) {
    return AliasSearchCompanion(
      alias: alias == null && nullToAbsent
          ? const Value.absent()
          : Value(alias),
    );
  }

  factory AliasSearchData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AliasSearchData(alias: serializer.fromJson<String?>(json['alias']));
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{'alias': serializer.toJson<String?>(alias)};
  }

  AliasSearchData copyWith({Value<String?> alias = const Value.absent()}) =>
      AliasSearchData(alias: alias.present ? alias.value : this.alias);
  AliasSearchData copyWithCompanion(AliasSearchCompanion data) {
    return AliasSearchData(
      alias: data.alias.present ? data.alias.value : this.alias,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AliasSearchData(')
          ..write('alias: $alias')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => alias.hashCode;
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AliasSearchData && other.alias == this.alias);
}

class AliasSearchCompanion extends UpdateCompanion<AliasSearchData> {
  final Value<String?> alias;
  final Value<int> rowid;
  const AliasSearchCompanion({
    this.alias = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AliasSearchCompanion.insert({
    this.alias = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  static Insertable<AliasSearchData> custom({
    Expression<String>? alias,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (alias != null) 'alias': alias,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AliasSearchCompanion copyWith({Value<String?>? alias, Value<int>? rowid}) {
    return AliasSearchCompanion(
      alias: alias ?? this.alias,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (alias.present) {
      map['alias'] = Variable<String>(alias.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AliasSearchCompanion(')
          ..write('alias: $alias, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WikiAliasesTable extends WikiAliases
    with TableInfo<$WikiAliasesTable, WikiAliasRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WikiAliasesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<int> entryId = GeneratedColumn<int>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES wiki_entries (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _aliasMeta = const VerificationMeta('alias');
  @override
  late final GeneratedColumn<String> alias = GeneratedColumn<String>(
    'alias',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _normalizedAliasMeta = const VerificationMeta(
    'normalizedAlias',
  );
  @override
  late final GeneratedColumn<String> normalizedAlias = GeneratedColumn<String>(
    'normalized_alias',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _autoGeneratedMeta = const VerificationMeta(
    'autoGenerated',
  );
  @override
  late final GeneratedColumn<bool> autoGenerated = GeneratedColumn<bool>(
    'auto_generated',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("auto_generated" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entryId,
    alias,
    normalizedAlias,
    autoGenerated,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'wiki_aliases';
  @override
  VerificationContext validateIntegrity(
    Insertable<WikiAliasRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('alias')) {
      context.handle(
        _aliasMeta,
        alias.isAcceptableOrUnknown(data['alias']!, _aliasMeta),
      );
    } else if (isInserting) {
      context.missing(_aliasMeta);
    }
    if (data.containsKey('normalized_alias')) {
      context.handle(
        _normalizedAliasMeta,
        normalizedAlias.isAcceptableOrUnknown(
          data['normalized_alias']!,
          _normalizedAliasMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_normalizedAliasMeta);
    }
    if (data.containsKey('auto_generated')) {
      context.handle(
        _autoGeneratedMeta,
        autoGenerated.isAcceptableOrUnknown(
          data['auto_generated']!,
          _autoGeneratedMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WikiAliasRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WikiAliasRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}entry_id'],
      )!,
      alias: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}alias'],
      )!,
      normalizedAlias: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}normalized_alias'],
      )!,
      autoGenerated: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}auto_generated'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $WikiAliasesTable createAlias(String alias) {
    return $WikiAliasesTable(attachedDatabase, alias);
  }
}

class WikiAliasRow extends DataClass implements Insertable<WikiAliasRow> {
  final int id;
  final int entryId;

  /// The surface form, as it should be read back: `M.O.`
  final String alias;

  /// `normalizeName(alias)` — folded, lowercased, punctuation collapsed.
  final String normalizedAlias;

  /// False once a person confirmed or typed it. An automatic alias may be
  /// revised by a later indexing run; a confirmed one may not.
  final bool autoGenerated;
  final int createdAt;
  const WikiAliasRow({
    required this.id,
    required this.entryId,
    required this.alias,
    required this.normalizedAlias,
    required this.autoGenerated,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['entry_id'] = Variable<int>(entryId);
    map['alias'] = Variable<String>(alias);
    map['normalized_alias'] = Variable<String>(normalizedAlias);
    map['auto_generated'] = Variable<bool>(autoGenerated);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  WikiAliasesCompanion toCompanion(bool nullToAbsent) {
    return WikiAliasesCompanion(
      id: Value(id),
      entryId: Value(entryId),
      alias: Value(alias),
      normalizedAlias: Value(normalizedAlias),
      autoGenerated: Value(autoGenerated),
      createdAt: Value(createdAt),
    );
  }

  factory WikiAliasRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WikiAliasRow(
      id: serializer.fromJson<int>(json['id']),
      entryId: serializer.fromJson<int>(json['entryId']),
      alias: serializer.fromJson<String>(json['alias']),
      normalizedAlias: serializer.fromJson<String>(json['normalizedAlias']),
      autoGenerated: serializer.fromJson<bool>(json['autoGenerated']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'entryId': serializer.toJson<int>(entryId),
      'alias': serializer.toJson<String>(alias),
      'normalizedAlias': serializer.toJson<String>(normalizedAlias),
      'autoGenerated': serializer.toJson<bool>(autoGenerated),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  WikiAliasRow copyWith({
    int? id,
    int? entryId,
    String? alias,
    String? normalizedAlias,
    bool? autoGenerated,
    int? createdAt,
  }) => WikiAliasRow(
    id: id ?? this.id,
    entryId: entryId ?? this.entryId,
    alias: alias ?? this.alias,
    normalizedAlias: normalizedAlias ?? this.normalizedAlias,
    autoGenerated: autoGenerated ?? this.autoGenerated,
    createdAt: createdAt ?? this.createdAt,
  );
  WikiAliasRow copyWithCompanion(WikiAliasesCompanion data) {
    return WikiAliasRow(
      id: data.id.present ? data.id.value : this.id,
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      alias: data.alias.present ? data.alias.value : this.alias,
      normalizedAlias: data.normalizedAlias.present
          ? data.normalizedAlias.value
          : this.normalizedAlias,
      autoGenerated: data.autoGenerated.present
          ? data.autoGenerated.value
          : this.autoGenerated,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WikiAliasRow(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('alias: $alias, ')
          ..write('normalizedAlias: $normalizedAlias, ')
          ..write('autoGenerated: $autoGenerated, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    entryId,
    alias,
    normalizedAlias,
    autoGenerated,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WikiAliasRow &&
          other.id == this.id &&
          other.entryId == this.entryId &&
          other.alias == this.alias &&
          other.normalizedAlias == this.normalizedAlias &&
          other.autoGenerated == this.autoGenerated &&
          other.createdAt == this.createdAt);
}

class WikiAliasesCompanion extends UpdateCompanion<WikiAliasRow> {
  final Value<int> id;
  final Value<int> entryId;
  final Value<String> alias;
  final Value<String> normalizedAlias;
  final Value<bool> autoGenerated;
  final Value<int> createdAt;
  const WikiAliasesCompanion({
    this.id = const Value.absent(),
    this.entryId = const Value.absent(),
    this.alias = const Value.absent(),
    this.normalizedAlias = const Value.absent(),
    this.autoGenerated = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  WikiAliasesCompanion.insert({
    this.id = const Value.absent(),
    required int entryId,
    required String alias,
    required String normalizedAlias,
    this.autoGenerated = const Value.absent(),
    required int createdAt,
  }) : entryId = Value(entryId),
       alias = Value(alias),
       normalizedAlias = Value(normalizedAlias),
       createdAt = Value(createdAt);
  static Insertable<WikiAliasRow> custom({
    Expression<int>? id,
    Expression<int>? entryId,
    Expression<String>? alias,
    Expression<String>? normalizedAlias,
    Expression<bool>? autoGenerated,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entryId != null) 'entry_id': entryId,
      if (alias != null) 'alias': alias,
      if (normalizedAlias != null) 'normalized_alias': normalizedAlias,
      if (autoGenerated != null) 'auto_generated': autoGenerated,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  WikiAliasesCompanion copyWith({
    Value<int>? id,
    Value<int>? entryId,
    Value<String>? alias,
    Value<String>? normalizedAlias,
    Value<bool>? autoGenerated,
    Value<int>? createdAt,
  }) {
    return WikiAliasesCompanion(
      id: id ?? this.id,
      entryId: entryId ?? this.entryId,
      alias: alias ?? this.alias,
      normalizedAlias: normalizedAlias ?? this.normalizedAlias,
      autoGenerated: autoGenerated ?? this.autoGenerated,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (entryId.present) {
      map['entry_id'] = Variable<int>(entryId.value);
    }
    if (alias.present) {
      map['alias'] = Variable<String>(alias.value);
    }
    if (normalizedAlias.present) {
      map['normalized_alias'] = Variable<String>(normalizedAlias.value);
    }
    if (autoGenerated.present) {
      map['auto_generated'] = Variable<bool>(autoGenerated.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WikiAliasesCompanion(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('alias: $alias, ')
          ..write('normalizedAlias: $normalizedAlias, ')
          ..write('autoGenerated: $autoGenerated, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $CorrectionsTable extends Corrections
    with TableInfo<$CorrectionsTable, CorrectionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CorrectionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _wrongMeta = const VerificationMeta('wrong');
  @override
  late final GeneratedColumn<String> wrong = GeneratedColumn<String>(
    'wrong',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _rightMeta = const VerificationMeta('right');
  @override
  late final GeneratedColumn<String> right = GeneratedColumn<String>(
    'right',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hitCountMeta = const VerificationMeta(
    'hitCount',
  );
  @override
  late final GeneratedColumn<int> hitCount = GeneratedColumn<int>(
    'hit_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, wrong, right, hitCount, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'corrections';
  @override
  VerificationContext validateIntegrity(
    Insertable<CorrectionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('wrong')) {
      context.handle(
        _wrongMeta,
        wrong.isAcceptableOrUnknown(data['wrong']!, _wrongMeta),
      );
    } else if (isInserting) {
      context.missing(_wrongMeta);
    }
    if (data.containsKey('right')) {
      context.handle(
        _rightMeta,
        right.isAcceptableOrUnknown(data['right']!, _rightMeta),
      );
    } else if (isInserting) {
      context.missing(_rightMeta);
    }
    if (data.containsKey('hit_count')) {
      context.handle(
        _hitCountMeta,
        hitCount.isAcceptableOrUnknown(data['hit_count']!, _hitCountMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CorrectionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CorrectionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      wrong: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}wrong'],
      )!,
      right: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}right'],
      )!,
      hitCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}hit_count'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $CorrectionsTable createAlias(String alias) {
    return $CorrectionsTable(attachedDatabase, alias);
  }
}

class CorrectionRow extends DataClass implements Insertable<CorrectionRow> {
  final int id;

  /// What the recognizer produced, normalized. Empty means "no misheard form" —
  /// a preferred spelling to preserve rather than a replacement to make.
  final String wrong;

  /// What it should say, casing included.
  final String right;

  /// How often this hint has been applied. Sorted on, so the prefix stays
  /// bounded when the list grows past what a 4096-token context can afford.
  final int hitCount;
  final int createdAt;
  const CorrectionRow({
    required this.id,
    required this.wrong,
    required this.right,
    required this.hitCount,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['wrong'] = Variable<String>(wrong);
    map['right'] = Variable<String>(right);
    map['hit_count'] = Variable<int>(hitCount);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  CorrectionsCompanion toCompanion(bool nullToAbsent) {
    return CorrectionsCompanion(
      id: Value(id),
      wrong: Value(wrong),
      right: Value(right),
      hitCount: Value(hitCount),
      createdAt: Value(createdAt),
    );
  }

  factory CorrectionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CorrectionRow(
      id: serializer.fromJson<int>(json['id']),
      wrong: serializer.fromJson<String>(json['wrong']),
      right: serializer.fromJson<String>(json['right']),
      hitCount: serializer.fromJson<int>(json['hitCount']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'wrong': serializer.toJson<String>(wrong),
      'right': serializer.toJson<String>(right),
      'hitCount': serializer.toJson<int>(hitCount),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  CorrectionRow copyWith({
    int? id,
    String? wrong,
    String? right,
    int? hitCount,
    int? createdAt,
  }) => CorrectionRow(
    id: id ?? this.id,
    wrong: wrong ?? this.wrong,
    right: right ?? this.right,
    hitCount: hitCount ?? this.hitCount,
    createdAt: createdAt ?? this.createdAt,
  );
  CorrectionRow copyWithCompanion(CorrectionsCompanion data) {
    return CorrectionRow(
      id: data.id.present ? data.id.value : this.id,
      wrong: data.wrong.present ? data.wrong.value : this.wrong,
      right: data.right.present ? data.right.value : this.right,
      hitCount: data.hitCount.present ? data.hitCount.value : this.hitCount,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CorrectionRow(')
          ..write('id: $id, ')
          ..write('wrong: $wrong, ')
          ..write('right: $right, ')
          ..write('hitCount: $hitCount, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, wrong, right, hitCount, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CorrectionRow &&
          other.id == this.id &&
          other.wrong == this.wrong &&
          other.right == this.right &&
          other.hitCount == this.hitCount &&
          other.createdAt == this.createdAt);
}

class CorrectionsCompanion extends UpdateCompanion<CorrectionRow> {
  final Value<int> id;
  final Value<String> wrong;
  final Value<String> right;
  final Value<int> hitCount;
  final Value<int> createdAt;
  const CorrectionsCompanion({
    this.id = const Value.absent(),
    this.wrong = const Value.absent(),
    this.right = const Value.absent(),
    this.hitCount = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  CorrectionsCompanion.insert({
    this.id = const Value.absent(),
    required String wrong,
    required String right,
    this.hitCount = const Value.absent(),
    required int createdAt,
  }) : wrong = Value(wrong),
       right = Value(right),
       createdAt = Value(createdAt);
  static Insertable<CorrectionRow> custom({
    Expression<int>? id,
    Expression<String>? wrong,
    Expression<String>? right,
    Expression<int>? hitCount,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (wrong != null) 'wrong': wrong,
      if (right != null) 'right': right,
      if (hitCount != null) 'hit_count': hitCount,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  CorrectionsCompanion copyWith({
    Value<int>? id,
    Value<String>? wrong,
    Value<String>? right,
    Value<int>? hitCount,
    Value<int>? createdAt,
  }) {
    return CorrectionsCompanion(
      id: id ?? this.id,
      wrong: wrong ?? this.wrong,
      right: right ?? this.right,
      hitCount: hitCount ?? this.hitCount,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (wrong.present) {
      map['wrong'] = Variable<String>(wrong.value);
    }
    if (right.present) {
      map['right'] = Variable<String>(right.value);
    }
    if (hitCount.present) {
      map['hit_count'] = Variable<int>(hitCount.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CorrectionsCompanion(')
          ..write('id: $id, ')
          ..write('wrong: $wrong, ')
          ..write('right: $right, ')
          ..write('hitCount: $hitCount, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $ModelsTable extends Models with TableInfo<$ModelsTable, ModelRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ModelsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<ModelKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<ModelKind>($ModelsTable.$converterkind);
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _relPathMeta = const VerificationMeta(
    'relPath',
  );
  @override
  late final GeneratedColumn<String> relPath = GeneratedColumn<String>(
    'rel_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expectedBytesMeta = const VerificationMeta(
    'expectedBytes',
  );
  @override
  late final GeneratedColumn<int> expectedBytes = GeneratedColumn<int>(
    'expected_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expectedSha256Meta = const VerificationMeta(
    'expectedSha256',
  );
  @override
  late final GeneratedColumn<String> expectedSha256 = GeneratedColumn<String>(
    'expected_sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _minRamBytesMeta = const VerificationMeta(
    'minRamBytes',
  );
  @override
  late final GeneratedColumn<int> minRamBytes = GeneratedColumn<int>(
    'min_ram_bytes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<ModelState, String> state =
      GeneratedColumn<String>(
        'state',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<ModelState>($ModelsTable.$converterstate);
  static const VerificationMeta _downloadedAtMeta = const VerificationMeta(
    'downloadedAt',
  );
  @override
  late final GeneratedColumn<int> downloadedAt = GeneratedColumn<int>(
    'downloaded_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _verifiedAtMeta = const VerificationMeta(
    'verifiedAt',
  );
  @override
  late final GeneratedColumn<int> verifiedAt = GeneratedColumn<int>(
    'verified_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sizeOnDiskMeta = const VerificationMeta(
    'sizeOnDisk',
  );
  @override
  late final GeneratedColumn<int> sizeOnDisk = GeneratedColumn<int>(
    'size_on_disk',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    displayName,
    relPath,
    expectedBytes,
    expectedSha256,
    minRamBytes,
    state,
    downloadedAt,
    verifiedAt,
    sizeOnDisk,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'models';
  @override
  VerificationContext validateIntegrity(
    Insertable<ModelRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('rel_path')) {
      context.handle(
        _relPathMeta,
        relPath.isAcceptableOrUnknown(data['rel_path']!, _relPathMeta),
      );
    } else if (isInserting) {
      context.missing(_relPathMeta);
    }
    if (data.containsKey('expected_bytes')) {
      context.handle(
        _expectedBytesMeta,
        expectedBytes.isAcceptableOrUnknown(
          data['expected_bytes']!,
          _expectedBytesMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_expectedBytesMeta);
    }
    if (data.containsKey('expected_sha256')) {
      context.handle(
        _expectedSha256Meta,
        expectedSha256.isAcceptableOrUnknown(
          data['expected_sha256']!,
          _expectedSha256Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_expectedSha256Meta);
    }
    if (data.containsKey('min_ram_bytes')) {
      context.handle(
        _minRamBytesMeta,
        minRamBytes.isAcceptableOrUnknown(
          data['min_ram_bytes']!,
          _minRamBytesMeta,
        ),
      );
    }
    if (data.containsKey('downloaded_at')) {
      context.handle(
        _downloadedAtMeta,
        downloadedAt.isAcceptableOrUnknown(
          data['downloaded_at']!,
          _downloadedAtMeta,
        ),
      );
    }
    if (data.containsKey('verified_at')) {
      context.handle(
        _verifiedAtMeta,
        verifiedAt.isAcceptableOrUnknown(data['verified_at']!, _verifiedAtMeta),
      );
    }
    if (data.containsKey('size_on_disk')) {
      context.handle(
        _sizeOnDiskMeta,
        sizeOnDisk.isAcceptableOrUnknown(
          data['size_on_disk']!,
          _sizeOnDiskMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ModelRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ModelRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: $ModelsTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      relPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rel_path'],
      )!,
      expectedBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}expected_bytes'],
      )!,
      expectedSha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}expected_sha256'],
      )!,
      minRamBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}min_ram_bytes'],
      ),
      state: $ModelsTable.$converterstate.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}state'],
        )!,
      ),
      downloadedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}downloaded_at'],
      ),
      verifiedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}verified_at'],
      ),
      sizeOnDisk: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_on_disk'],
      ),
    );
  }

  @override
  $ModelsTable createAlias(String alias) {
    return $ModelsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<ModelKind, String, String> $converterkind =
      const EnumNameConverter<ModelKind>(ModelKind.values);
  static JsonTypeConverter2<ModelState, String, String> $converterstate =
      const EnumNameConverter<ModelState>(ModelState.values);
}

class ModelRow extends DataClass implements Insertable<ModelRow> {
  /// Matches [ModelSpec.id].
  final String id;
  final ModelKind kind;

  /// Denormalized from the catalog so an entry removed from a later build still
  /// has a name in the storage list. A file the app no longer knows about still
  /// takes up space, and the user still needs to be able to delete it.
  final String displayName;

  /// Directory under the models root, relative. Absolute paths do not survive
  /// an iOS app update — the container UUID changes.
  final String relPath;
  final int expectedBytes;
  final String expectedSha256;

  /// Below this, the model is listed but marked unavailable on this device.
  final int? minRamBytes;
  final ModelState state;
  final int? downloadedAt;

  /// When the full SHA-256 pass last succeeded. Null means it has never run.
  final int? verifiedAt;

  /// Actual bytes on disk, which is what the storage breakdown adds up — not
  /// [expectedBytes], because a partial download occupies space too.
  final int? sizeOnDisk;
  const ModelRow({
    required this.id,
    required this.kind,
    required this.displayName,
    required this.relPath,
    required this.expectedBytes,
    required this.expectedSha256,
    this.minRamBytes,
    required this.state,
    this.downloadedAt,
    this.verifiedAt,
    this.sizeOnDisk,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    {
      map['kind'] = Variable<String>($ModelsTable.$converterkind.toSql(kind));
    }
    map['display_name'] = Variable<String>(displayName);
    map['rel_path'] = Variable<String>(relPath);
    map['expected_bytes'] = Variable<int>(expectedBytes);
    map['expected_sha256'] = Variable<String>(expectedSha256);
    if (!nullToAbsent || minRamBytes != null) {
      map['min_ram_bytes'] = Variable<int>(minRamBytes);
    }
    {
      map['state'] = Variable<String>(
        $ModelsTable.$converterstate.toSql(state),
      );
    }
    if (!nullToAbsent || downloadedAt != null) {
      map['downloaded_at'] = Variable<int>(downloadedAt);
    }
    if (!nullToAbsent || verifiedAt != null) {
      map['verified_at'] = Variable<int>(verifiedAt);
    }
    if (!nullToAbsent || sizeOnDisk != null) {
      map['size_on_disk'] = Variable<int>(sizeOnDisk);
    }
    return map;
  }

  ModelsCompanion toCompanion(bool nullToAbsent) {
    return ModelsCompanion(
      id: Value(id),
      kind: Value(kind),
      displayName: Value(displayName),
      relPath: Value(relPath),
      expectedBytes: Value(expectedBytes),
      expectedSha256: Value(expectedSha256),
      minRamBytes: minRamBytes == null && nullToAbsent
          ? const Value.absent()
          : Value(minRamBytes),
      state: Value(state),
      downloadedAt: downloadedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(downloadedAt),
      verifiedAt: verifiedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(verifiedAt),
      sizeOnDisk: sizeOnDisk == null && nullToAbsent
          ? const Value.absent()
          : Value(sizeOnDisk),
    );
  }

  factory ModelRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ModelRow(
      id: serializer.fromJson<String>(json['id']),
      kind: $ModelsTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      displayName: serializer.fromJson<String>(json['displayName']),
      relPath: serializer.fromJson<String>(json['relPath']),
      expectedBytes: serializer.fromJson<int>(json['expectedBytes']),
      expectedSha256: serializer.fromJson<String>(json['expectedSha256']),
      minRamBytes: serializer.fromJson<int?>(json['minRamBytes']),
      state: $ModelsTable.$converterstate.fromJson(
        serializer.fromJson<String>(json['state']),
      ),
      downloadedAt: serializer.fromJson<int?>(json['downloadedAt']),
      verifiedAt: serializer.fromJson<int?>(json['verifiedAt']),
      sizeOnDisk: serializer.fromJson<int?>(json['sizeOnDisk']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(
        $ModelsTable.$converterkind.toJson(kind),
      ),
      'displayName': serializer.toJson<String>(displayName),
      'relPath': serializer.toJson<String>(relPath),
      'expectedBytes': serializer.toJson<int>(expectedBytes),
      'expectedSha256': serializer.toJson<String>(expectedSha256),
      'minRamBytes': serializer.toJson<int?>(minRamBytes),
      'state': serializer.toJson<String>(
        $ModelsTable.$converterstate.toJson(state),
      ),
      'downloadedAt': serializer.toJson<int?>(downloadedAt),
      'verifiedAt': serializer.toJson<int?>(verifiedAt),
      'sizeOnDisk': serializer.toJson<int?>(sizeOnDisk),
    };
  }

  ModelRow copyWith({
    String? id,
    ModelKind? kind,
    String? displayName,
    String? relPath,
    int? expectedBytes,
    String? expectedSha256,
    Value<int?> minRamBytes = const Value.absent(),
    ModelState? state,
    Value<int?> downloadedAt = const Value.absent(),
    Value<int?> verifiedAt = const Value.absent(),
    Value<int?> sizeOnDisk = const Value.absent(),
  }) => ModelRow(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    displayName: displayName ?? this.displayName,
    relPath: relPath ?? this.relPath,
    expectedBytes: expectedBytes ?? this.expectedBytes,
    expectedSha256: expectedSha256 ?? this.expectedSha256,
    minRamBytes: minRamBytes.present ? minRamBytes.value : this.minRamBytes,
    state: state ?? this.state,
    downloadedAt: downloadedAt.present ? downloadedAt.value : this.downloadedAt,
    verifiedAt: verifiedAt.present ? verifiedAt.value : this.verifiedAt,
    sizeOnDisk: sizeOnDisk.present ? sizeOnDisk.value : this.sizeOnDisk,
  );
  ModelRow copyWithCompanion(ModelsCompanion data) {
    return ModelRow(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      relPath: data.relPath.present ? data.relPath.value : this.relPath,
      expectedBytes: data.expectedBytes.present
          ? data.expectedBytes.value
          : this.expectedBytes,
      expectedSha256: data.expectedSha256.present
          ? data.expectedSha256.value
          : this.expectedSha256,
      minRamBytes: data.minRamBytes.present
          ? data.minRamBytes.value
          : this.minRamBytes,
      state: data.state.present ? data.state.value : this.state,
      downloadedAt: data.downloadedAt.present
          ? data.downloadedAt.value
          : this.downloadedAt,
      verifiedAt: data.verifiedAt.present
          ? data.verifiedAt.value
          : this.verifiedAt,
      sizeOnDisk: data.sizeOnDisk.present
          ? data.sizeOnDisk.value
          : this.sizeOnDisk,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ModelRow(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('displayName: $displayName, ')
          ..write('relPath: $relPath, ')
          ..write('expectedBytes: $expectedBytes, ')
          ..write('expectedSha256: $expectedSha256, ')
          ..write('minRamBytes: $minRamBytes, ')
          ..write('state: $state, ')
          ..write('downloadedAt: $downloadedAt, ')
          ..write('verifiedAt: $verifiedAt, ')
          ..write('sizeOnDisk: $sizeOnDisk')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    displayName,
    relPath,
    expectedBytes,
    expectedSha256,
    minRamBytes,
    state,
    downloadedAt,
    verifiedAt,
    sizeOnDisk,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ModelRow &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.displayName == this.displayName &&
          other.relPath == this.relPath &&
          other.expectedBytes == this.expectedBytes &&
          other.expectedSha256 == this.expectedSha256 &&
          other.minRamBytes == this.minRamBytes &&
          other.state == this.state &&
          other.downloadedAt == this.downloadedAt &&
          other.verifiedAt == this.verifiedAt &&
          other.sizeOnDisk == this.sizeOnDisk);
}

class ModelsCompanion extends UpdateCompanion<ModelRow> {
  final Value<String> id;
  final Value<ModelKind> kind;
  final Value<String> displayName;
  final Value<String> relPath;
  final Value<int> expectedBytes;
  final Value<String> expectedSha256;
  final Value<int?> minRamBytes;
  final Value<ModelState> state;
  final Value<int?> downloadedAt;
  final Value<int?> verifiedAt;
  final Value<int?> sizeOnDisk;
  final Value<int> rowid;
  const ModelsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.displayName = const Value.absent(),
    this.relPath = const Value.absent(),
    this.expectedBytes = const Value.absent(),
    this.expectedSha256 = const Value.absent(),
    this.minRamBytes = const Value.absent(),
    this.state = const Value.absent(),
    this.downloadedAt = const Value.absent(),
    this.verifiedAt = const Value.absent(),
    this.sizeOnDisk = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ModelsCompanion.insert({
    required String id,
    required ModelKind kind,
    required String displayName,
    required String relPath,
    required int expectedBytes,
    required String expectedSha256,
    this.minRamBytes = const Value.absent(),
    required ModelState state,
    this.downloadedAt = const Value.absent(),
    this.verifiedAt = const Value.absent(),
    this.sizeOnDisk = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       kind = Value(kind),
       displayName = Value(displayName),
       relPath = Value(relPath),
       expectedBytes = Value(expectedBytes),
       expectedSha256 = Value(expectedSha256),
       state = Value(state);
  static Insertable<ModelRow> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? displayName,
    Expression<String>? relPath,
    Expression<int>? expectedBytes,
    Expression<String>? expectedSha256,
    Expression<int>? minRamBytes,
    Expression<String>? state,
    Expression<int>? downloadedAt,
    Expression<int>? verifiedAt,
    Expression<int>? sizeOnDisk,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (displayName != null) 'display_name': displayName,
      if (relPath != null) 'rel_path': relPath,
      if (expectedBytes != null) 'expected_bytes': expectedBytes,
      if (expectedSha256 != null) 'expected_sha256': expectedSha256,
      if (minRamBytes != null) 'min_ram_bytes': minRamBytes,
      if (state != null) 'state': state,
      if (downloadedAt != null) 'downloaded_at': downloadedAt,
      if (verifiedAt != null) 'verified_at': verifiedAt,
      if (sizeOnDisk != null) 'size_on_disk': sizeOnDisk,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ModelsCompanion copyWith({
    Value<String>? id,
    Value<ModelKind>? kind,
    Value<String>? displayName,
    Value<String>? relPath,
    Value<int>? expectedBytes,
    Value<String>? expectedSha256,
    Value<int?>? minRamBytes,
    Value<ModelState>? state,
    Value<int?>? downloadedAt,
    Value<int?>? verifiedAt,
    Value<int?>? sizeOnDisk,
    Value<int>? rowid,
  }) {
    return ModelsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      displayName: displayName ?? this.displayName,
      relPath: relPath ?? this.relPath,
      expectedBytes: expectedBytes ?? this.expectedBytes,
      expectedSha256: expectedSha256 ?? this.expectedSha256,
      minRamBytes: minRamBytes ?? this.minRamBytes,
      state: state ?? this.state,
      downloadedAt: downloadedAt ?? this.downloadedAt,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      sizeOnDisk: sizeOnDisk ?? this.sizeOnDisk,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $ModelsTable.$converterkind.toSql(kind.value),
      );
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (relPath.present) {
      map['rel_path'] = Variable<String>(relPath.value);
    }
    if (expectedBytes.present) {
      map['expected_bytes'] = Variable<int>(expectedBytes.value);
    }
    if (expectedSha256.present) {
      map['expected_sha256'] = Variable<String>(expectedSha256.value);
    }
    if (minRamBytes.present) {
      map['min_ram_bytes'] = Variable<int>(minRamBytes.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(
        $ModelsTable.$converterstate.toSql(state.value),
      );
    }
    if (downloadedAt.present) {
      map['downloaded_at'] = Variable<int>(downloadedAt.value);
    }
    if (verifiedAt.present) {
      map['verified_at'] = Variable<int>(verifiedAt.value);
    }
    if (sizeOnDisk.present) {
      map['size_on_disk'] = Variable<int>(sizeOnDisk.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ModelsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('displayName: $displayName, ')
          ..write('relPath: $relPath, ')
          ..write('expectedBytes: $expectedBytes, ')
          ..write('expectedSha256: $expectedSha256, ')
          ..write('minRamBytes: $minRamBytes, ')
          ..write('state: $state, ')
          ..write('downloadedAt: $downloadedAt, ')
          ..write('verifiedAt: $verifiedAt, ')
          ..write('sizeOnDisk: $sizeOnDisk, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SettingsTable extends Settings
    with TableInfo<$SettingsTable, SettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<SettingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  SettingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SettingRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SettingsTable createAlias(String alias) {
    return $SettingsTable(attachedDatabase, alias);
  }
}

class SettingRow extends DataClass implements Insertable<SettingRow> {
  /// One of the `PreferenceKey` constants. Never a user-supplied string.
  final String key;

  /// Opaque to this layer. Interpreting it is `Preferences`' job, and an
  /// unreadable value must degrade to the default rather than throw — a
  /// preference row is never worth failing a launch over.
  final String value;
  final int updatedAt;
  const SettingRow({
    required this.key,
    required this.value,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SettingsCompanion toCompanion(bool nullToAbsent) {
    return SettingsCompanion(
      key: Value(key),
      value: Value(value),
      updatedAt: Value(updatedAt),
    );
  }

  factory SettingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SettingRow(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  SettingRow copyWith({String? key, String? value, int? updatedAt}) =>
      SettingRow(
        key: key ?? this.key,
        value: value ?? this.value,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  SettingRow copyWithCompanion(SettingsCompanion data) {
    return SettingRow(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SettingRow(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SettingRow &&
          other.key == this.key &&
          other.value == this.value &&
          other.updatedAt == this.updatedAt);
}

class SettingsCompanion extends UpdateCompanion<SettingRow> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SettingsCompanion.insert({
    required String key,
    required String value,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value),
       updatedAt = Value(updatedAt);
  static Insertable<SettingRow> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SpeakerSamplesTable extends SpeakerSamples
    with TableInfo<$SpeakerSamplesTable, SpeakerSampleRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SpeakerSamplesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _speakerIdMeta = const VerificationMeta(
    'speakerId',
  );
  @override
  late final GeneratedColumn<int> speakerId = GeneratedColumn<int>(
    'speaker_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES speakers (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _recordingIdMeta = const VerificationMeta(
    'recordingId',
  );
  @override
  late final GeneratedColumn<int> recordingId = GeneratedColumn<int>(
    'recording_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES recordings (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _embeddingMeta = const VerificationMeta(
    'embedding',
  );
  @override
  late final GeneratedColumn<Uint8List> embedding = GeneratedColumn<Uint8List>(
    'embedding',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _embeddingModelIdMeta = const VerificationMeta(
    'embeddingModelId',
  );
  @override
  late final GeneratedColumn<String> embeddingModelId = GeneratedColumn<String>(
    'embedding_model_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    speakerId,
    recordingId,
    startMs,
    endMs,
    embedding,
    embeddingModelId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'speaker_samples';
  @override
  VerificationContext validateIntegrity(
    Insertable<SpeakerSampleRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('speaker_id')) {
      context.handle(
        _speakerIdMeta,
        speakerId.isAcceptableOrUnknown(data['speaker_id']!, _speakerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_speakerIdMeta);
    }
    if (data.containsKey('recording_id')) {
      context.handle(
        _recordingIdMeta,
        recordingId.isAcceptableOrUnknown(
          data['recording_id']!,
          _recordingIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_recordingIdMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    if (data.containsKey('embedding')) {
      context.handle(
        _embeddingMeta,
        embedding.isAcceptableOrUnknown(data['embedding']!, _embeddingMeta),
      );
    } else if (isInserting) {
      context.missing(_embeddingMeta);
    }
    if (data.containsKey('embedding_model_id')) {
      context.handle(
        _embeddingModelIdMeta,
        embeddingModelId.isAcceptableOrUnknown(
          data['embedding_model_id']!,
          _embeddingModelIdMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SpeakerSampleRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SpeakerSampleRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      speakerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}speaker_id'],
      )!,
      recordingId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recording_id'],
      )!,
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
      embedding: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}embedding'],
      )!,
      embeddingModelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}embedding_model_id'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SpeakerSamplesTable createAlias(String alias) {
    return $SpeakerSamplesTable(attachedDatabase, alias);
  }
}

class SpeakerSampleRow extends DataClass
    implements Insertable<SpeakerSampleRow> {
  final int id;
  final int speakerId;
  final int recordingId;

  /// Where in the recording this voice was heard. Enough to play it back when
  /// the user asks *"why did you think that was Maya?"*.
  final int startMs;
  final int endMs;

  /// The embedding as it was computed, before any averaging.
  final Uint8List embedding;

  /// Which embedding space this vector lives in.
  ///
  /// Denormalized from `speakers.embeddingModelId` rather than joined, and that
  /// is the point: the re-cluster this table exists for runs *across* speakers,
  /// including speakers that have since been merged into one another. Reaching
  /// the model id through the parent means the rows whose parent was merged
  /// away answer the wrong question, or no question at all.
  ///
  /// Nullable only because rows written before schema v6 predate the column;
  /// the migration backfills every one of them from its speaker, because NULL
  /// would mean "unknown space", which is false and would silently exclude
  /// those rows from the very re-cluster they were kept for.
  final String? embeddingModelId;
  final int createdAt;
  const SpeakerSampleRow({
    required this.id,
    required this.speakerId,
    required this.recordingId,
    required this.startMs,
    required this.endMs,
    required this.embedding,
    this.embeddingModelId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['speaker_id'] = Variable<int>(speakerId);
    map['recording_id'] = Variable<int>(recordingId);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    map['embedding'] = Variable<Uint8List>(embedding);
    if (!nullToAbsent || embeddingModelId != null) {
      map['embedding_model_id'] = Variable<String>(embeddingModelId);
    }
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  SpeakerSamplesCompanion toCompanion(bool nullToAbsent) {
    return SpeakerSamplesCompanion(
      id: Value(id),
      speakerId: Value(speakerId),
      recordingId: Value(recordingId),
      startMs: Value(startMs),
      endMs: Value(endMs),
      embedding: Value(embedding),
      embeddingModelId: embeddingModelId == null && nullToAbsent
          ? const Value.absent()
          : Value(embeddingModelId),
      createdAt: Value(createdAt),
    );
  }

  factory SpeakerSampleRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SpeakerSampleRow(
      id: serializer.fromJson<int>(json['id']),
      speakerId: serializer.fromJson<int>(json['speakerId']),
      recordingId: serializer.fromJson<int>(json['recordingId']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
      embedding: serializer.fromJson<Uint8List>(json['embedding']),
      embeddingModelId: serializer.fromJson<String?>(json['embeddingModelId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'speakerId': serializer.toJson<int>(speakerId),
      'recordingId': serializer.toJson<int>(recordingId),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
      'embedding': serializer.toJson<Uint8List>(embedding),
      'embeddingModelId': serializer.toJson<String?>(embeddingModelId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  SpeakerSampleRow copyWith({
    int? id,
    int? speakerId,
    int? recordingId,
    int? startMs,
    int? endMs,
    Uint8List? embedding,
    Value<String?> embeddingModelId = const Value.absent(),
    int? createdAt,
  }) => SpeakerSampleRow(
    id: id ?? this.id,
    speakerId: speakerId ?? this.speakerId,
    recordingId: recordingId ?? this.recordingId,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    embedding: embedding ?? this.embedding,
    embeddingModelId: embeddingModelId.present
        ? embeddingModelId.value
        : this.embeddingModelId,
    createdAt: createdAt ?? this.createdAt,
  );
  SpeakerSampleRow copyWithCompanion(SpeakerSamplesCompanion data) {
    return SpeakerSampleRow(
      id: data.id.present ? data.id.value : this.id,
      speakerId: data.speakerId.present ? data.speakerId.value : this.speakerId,
      recordingId: data.recordingId.present
          ? data.recordingId.value
          : this.recordingId,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
      embedding: data.embedding.present ? data.embedding.value : this.embedding,
      embeddingModelId: data.embeddingModelId.present
          ? data.embeddingModelId.value
          : this.embeddingModelId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SpeakerSampleRow(')
          ..write('id: $id, ')
          ..write('speakerId: $speakerId, ')
          ..write('recordingId: $recordingId, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('embedding: $embedding, ')
          ..write('embeddingModelId: $embeddingModelId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    speakerId,
    recordingId,
    startMs,
    endMs,
    $driftBlobEquality.hash(embedding),
    embeddingModelId,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SpeakerSampleRow &&
          other.id == this.id &&
          other.speakerId == this.speakerId &&
          other.recordingId == this.recordingId &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          $driftBlobEquality.equals(other.embedding, this.embedding) &&
          other.embeddingModelId == this.embeddingModelId &&
          other.createdAt == this.createdAt);
}

class SpeakerSamplesCompanion extends UpdateCompanion<SpeakerSampleRow> {
  final Value<int> id;
  final Value<int> speakerId;
  final Value<int> recordingId;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<Uint8List> embedding;
  final Value<String?> embeddingModelId;
  final Value<int> createdAt;
  const SpeakerSamplesCompanion({
    this.id = const Value.absent(),
    this.speakerId = const Value.absent(),
    this.recordingId = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.embedding = const Value.absent(),
    this.embeddingModelId = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  SpeakerSamplesCompanion.insert({
    this.id = const Value.absent(),
    required int speakerId,
    required int recordingId,
    required int startMs,
    required int endMs,
    required Uint8List embedding,
    this.embeddingModelId = const Value.absent(),
    required int createdAt,
  }) : speakerId = Value(speakerId),
       recordingId = Value(recordingId),
       startMs = Value(startMs),
       endMs = Value(endMs),
       embedding = Value(embedding),
       createdAt = Value(createdAt);
  static Insertable<SpeakerSampleRow> custom({
    Expression<int>? id,
    Expression<int>? speakerId,
    Expression<int>? recordingId,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<Uint8List>? embedding,
    Expression<String>? embeddingModelId,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (speakerId != null) 'speaker_id': speakerId,
      if (recordingId != null) 'recording_id': recordingId,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (embedding != null) 'embedding': embedding,
      if (embeddingModelId != null) 'embedding_model_id': embeddingModelId,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  SpeakerSamplesCompanion copyWith({
    Value<int>? id,
    Value<int>? speakerId,
    Value<int>? recordingId,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<Uint8List>? embedding,
    Value<String?>? embeddingModelId,
    Value<int>? createdAt,
  }) {
    return SpeakerSamplesCompanion(
      id: id ?? this.id,
      speakerId: speakerId ?? this.speakerId,
      recordingId: recordingId ?? this.recordingId,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      embedding: embedding ?? this.embedding,
      embeddingModelId: embeddingModelId ?? this.embeddingModelId,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (speakerId.present) {
      map['speaker_id'] = Variable<int>(speakerId.value);
    }
    if (recordingId.present) {
      map['recording_id'] = Variable<int>(recordingId.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (embedding.present) {
      map['embedding'] = Variable<Uint8List>(embedding.value);
    }
    if (embeddingModelId.present) {
      map['embedding_model_id'] = Variable<String>(embeddingModelId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SpeakerSamplesCompanion(')
          ..write('id: $id, ')
          ..write('speakerId: $speakerId, ')
          ..write('recordingId: $recordingId, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('embedding: $embedding, ')
          ..write('embeddingModelId: $embeddingModelId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $WikiLinksTable extends WikiLinks
    with TableInfo<$WikiLinksTable, WikiLinkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WikiLinksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<int> entryId = GeneratedColumn<int>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES wiki_entries (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _recordingIdMeta = const VerificationMeta(
    'recordingId',
  );
  @override
  late final GeneratedColumn<int> recordingId = GeneratedColumn<int>(
    'recording_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES recordings (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _segmentIdMeta = const VerificationMeta(
    'segmentId',
  );
  @override
  late final GeneratedColumn<int> segmentId = GeneratedColumn<int>(
    'segment_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES transcript_segments (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _noteIdMeta = const VerificationMeta('noteId');
  @override
  late final GeneratedColumn<int> noteId = GeneratedColumn<int>(
    'note_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES notes (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _relevanceMeta = const VerificationMeta(
    'relevance',
  );
  @override
  late final GeneratedColumn<double> relevance = GeneratedColumn<double>(
    'relevance',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _excerptMeta = const VerificationMeta(
    'excerpt',
  );
  @override
  late final GeneratedColumn<String> excerpt = GeneratedColumn<String>(
    'excerpt',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entryId,
    recordingId,
    segmentId,
    noteId,
    relevance,
    excerpt,
    occurredAt,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'wiki_links';
  @override
  VerificationContext validateIntegrity(
    Insertable<WikiLinkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('recording_id')) {
      context.handle(
        _recordingIdMeta,
        recordingId.isAcceptableOrUnknown(
          data['recording_id']!,
          _recordingIdMeta,
        ),
      );
    }
    if (data.containsKey('segment_id')) {
      context.handle(
        _segmentIdMeta,
        segmentId.isAcceptableOrUnknown(data['segment_id']!, _segmentIdMeta),
      );
    }
    if (data.containsKey('note_id')) {
      context.handle(
        _noteIdMeta,
        noteId.isAcceptableOrUnknown(data['note_id']!, _noteIdMeta),
      );
    }
    if (data.containsKey('relevance')) {
      context.handle(
        _relevanceMeta,
        relevance.isAcceptableOrUnknown(data['relevance']!, _relevanceMeta),
      );
    }
    if (data.containsKey('excerpt')) {
      context.handle(
        _excerptMeta,
        excerpt.isAcceptableOrUnknown(data['excerpt']!, _excerptMeta),
      );
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_occurredAtMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WikiLinkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WikiLinkRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}entry_id'],
      )!,
      recordingId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recording_id'],
      ),
      segmentId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}segment_id'],
      ),
      noteId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}note_id'],
      ),
      relevance: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}relevance'],
      )!,
      excerpt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}excerpt'],
      )!,
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurred_at'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $WikiLinksTable createAlias(String alias) {
    return $WikiLinksTable(attachedDatabase, alias);
  }
}

class WikiLinkRow extends DataClass implements Insertable<WikiLinkRow> {
  final int id;
  final int entryId;
  final int? recordingId;

  /// The utterance the mention was found in, when it was found in one.
  final int? segmentId;

  /// Set instead of [segmentId] when the mention came from a summary or action
  /// item rather than from speech.
  final int? noteId;

  /// How central the entry is to this recording. Drives ordering within a day,
  /// not across the archive — [occurredAt] does that.
  final double relevance;

  /// The quote, captured when the link was written.
  ///
  /// Stored rather than read back through [segmentId] at display time so the
  /// entry page renders from one indexed query, and so a mention survives its
  /// segment being re-cleaned underneath it.
  final String excerpt;

  /// `recordings.startedAt + segment.startMs`, denormalized on purpose.
  ///
  /// The Index screen caps a busy entry at the 50 most recent mentions and
  /// shows the date of the first. Both are one indexed sort on this column.
  /// Deriving it would make every entry open a three-way join sorted on a
  /// joined column, which `docs/eng/05-data-layer.md` §6 rules out for a screen.
  final int occurredAt;
  final int createdAt;
  const WikiLinkRow({
    required this.id,
    required this.entryId,
    this.recordingId,
    this.segmentId,
    this.noteId,
    required this.relevance,
    required this.excerpt,
    required this.occurredAt,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['entry_id'] = Variable<int>(entryId);
    if (!nullToAbsent || recordingId != null) {
      map['recording_id'] = Variable<int>(recordingId);
    }
    if (!nullToAbsent || segmentId != null) {
      map['segment_id'] = Variable<int>(segmentId);
    }
    if (!nullToAbsent || noteId != null) {
      map['note_id'] = Variable<int>(noteId);
    }
    map['relevance'] = Variable<double>(relevance);
    map['excerpt'] = Variable<String>(excerpt);
    map['occurred_at'] = Variable<int>(occurredAt);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  WikiLinksCompanion toCompanion(bool nullToAbsent) {
    return WikiLinksCompanion(
      id: Value(id),
      entryId: Value(entryId),
      recordingId: recordingId == null && nullToAbsent
          ? const Value.absent()
          : Value(recordingId),
      segmentId: segmentId == null && nullToAbsent
          ? const Value.absent()
          : Value(segmentId),
      noteId: noteId == null && nullToAbsent
          ? const Value.absent()
          : Value(noteId),
      relevance: Value(relevance),
      excerpt: Value(excerpt),
      occurredAt: Value(occurredAt),
      createdAt: Value(createdAt),
    );
  }

  factory WikiLinkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WikiLinkRow(
      id: serializer.fromJson<int>(json['id']),
      entryId: serializer.fromJson<int>(json['entryId']),
      recordingId: serializer.fromJson<int?>(json['recordingId']),
      segmentId: serializer.fromJson<int?>(json['segmentId']),
      noteId: serializer.fromJson<int?>(json['noteId']),
      relevance: serializer.fromJson<double>(json['relevance']),
      excerpt: serializer.fromJson<String>(json['excerpt']),
      occurredAt: serializer.fromJson<int>(json['occurredAt']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'entryId': serializer.toJson<int>(entryId),
      'recordingId': serializer.toJson<int?>(recordingId),
      'segmentId': serializer.toJson<int?>(segmentId),
      'noteId': serializer.toJson<int?>(noteId),
      'relevance': serializer.toJson<double>(relevance),
      'excerpt': serializer.toJson<String>(excerpt),
      'occurredAt': serializer.toJson<int>(occurredAt),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  WikiLinkRow copyWith({
    int? id,
    int? entryId,
    Value<int?> recordingId = const Value.absent(),
    Value<int?> segmentId = const Value.absent(),
    Value<int?> noteId = const Value.absent(),
    double? relevance,
    String? excerpt,
    int? occurredAt,
    int? createdAt,
  }) => WikiLinkRow(
    id: id ?? this.id,
    entryId: entryId ?? this.entryId,
    recordingId: recordingId.present ? recordingId.value : this.recordingId,
    segmentId: segmentId.present ? segmentId.value : this.segmentId,
    noteId: noteId.present ? noteId.value : this.noteId,
    relevance: relevance ?? this.relevance,
    excerpt: excerpt ?? this.excerpt,
    occurredAt: occurredAt ?? this.occurredAt,
    createdAt: createdAt ?? this.createdAt,
  );
  WikiLinkRow copyWithCompanion(WikiLinksCompanion data) {
    return WikiLinkRow(
      id: data.id.present ? data.id.value : this.id,
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      recordingId: data.recordingId.present
          ? data.recordingId.value
          : this.recordingId,
      segmentId: data.segmentId.present ? data.segmentId.value : this.segmentId,
      noteId: data.noteId.present ? data.noteId.value : this.noteId,
      relevance: data.relevance.present ? data.relevance.value : this.relevance,
      excerpt: data.excerpt.present ? data.excerpt.value : this.excerpt,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WikiLinkRow(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('recordingId: $recordingId, ')
          ..write('segmentId: $segmentId, ')
          ..write('noteId: $noteId, ')
          ..write('relevance: $relevance, ')
          ..write('excerpt: $excerpt, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    entryId,
    recordingId,
    segmentId,
    noteId,
    relevance,
    excerpt,
    occurredAt,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WikiLinkRow &&
          other.id == this.id &&
          other.entryId == this.entryId &&
          other.recordingId == this.recordingId &&
          other.segmentId == this.segmentId &&
          other.noteId == this.noteId &&
          other.relevance == this.relevance &&
          other.excerpt == this.excerpt &&
          other.occurredAt == this.occurredAt &&
          other.createdAt == this.createdAt);
}

class WikiLinksCompanion extends UpdateCompanion<WikiLinkRow> {
  final Value<int> id;
  final Value<int> entryId;
  final Value<int?> recordingId;
  final Value<int?> segmentId;
  final Value<int?> noteId;
  final Value<double> relevance;
  final Value<String> excerpt;
  final Value<int> occurredAt;
  final Value<int> createdAt;
  const WikiLinksCompanion({
    this.id = const Value.absent(),
    this.entryId = const Value.absent(),
    this.recordingId = const Value.absent(),
    this.segmentId = const Value.absent(),
    this.noteId = const Value.absent(),
    this.relevance = const Value.absent(),
    this.excerpt = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  WikiLinksCompanion.insert({
    this.id = const Value.absent(),
    required int entryId,
    this.recordingId = const Value.absent(),
    this.segmentId = const Value.absent(),
    this.noteId = const Value.absent(),
    this.relevance = const Value.absent(),
    this.excerpt = const Value.absent(),
    required int occurredAt,
    required int createdAt,
  }) : entryId = Value(entryId),
       occurredAt = Value(occurredAt),
       createdAt = Value(createdAt);
  static Insertable<WikiLinkRow> custom({
    Expression<int>? id,
    Expression<int>? entryId,
    Expression<int>? recordingId,
    Expression<int>? segmentId,
    Expression<int>? noteId,
    Expression<double>? relevance,
    Expression<String>? excerpt,
    Expression<int>? occurredAt,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entryId != null) 'entry_id': entryId,
      if (recordingId != null) 'recording_id': recordingId,
      if (segmentId != null) 'segment_id': segmentId,
      if (noteId != null) 'note_id': noteId,
      if (relevance != null) 'relevance': relevance,
      if (excerpt != null) 'excerpt': excerpt,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  WikiLinksCompanion copyWith({
    Value<int>? id,
    Value<int>? entryId,
    Value<int?>? recordingId,
    Value<int?>? segmentId,
    Value<int?>? noteId,
    Value<double>? relevance,
    Value<String>? excerpt,
    Value<int>? occurredAt,
    Value<int>? createdAt,
  }) {
    return WikiLinksCompanion(
      id: id ?? this.id,
      entryId: entryId ?? this.entryId,
      recordingId: recordingId ?? this.recordingId,
      segmentId: segmentId ?? this.segmentId,
      noteId: noteId ?? this.noteId,
      relevance: relevance ?? this.relevance,
      excerpt: excerpt ?? this.excerpt,
      occurredAt: occurredAt ?? this.occurredAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (entryId.present) {
      map['entry_id'] = Variable<int>(entryId.value);
    }
    if (recordingId.present) {
      map['recording_id'] = Variable<int>(recordingId.value);
    }
    if (segmentId.present) {
      map['segment_id'] = Variable<int>(segmentId.value);
    }
    if (noteId.present) {
      map['note_id'] = Variable<int>(noteId.value);
    }
    if (relevance.present) {
      map['relevance'] = Variable<double>(relevance.value);
    }
    if (excerpt.present) {
      map['excerpt'] = Variable<String>(excerpt.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>(occurredAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WikiLinksCompanion(')
          ..write('id: $id, ')
          ..write('entryId: $entryId, ')
          ..write('recordingId: $recordingId, ')
          ..write('segmentId: $segmentId, ')
          ..write('noteId: $noteId, ')
          ..write('relevance: $relevance, ')
          ..write('excerpt: $excerpt, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $WikiSuggestionsTable extends WikiSuggestions
    with TableInfo<$WikiSuggestionsTable, WikiSuggestionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WikiSuggestionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<WikiSuggestionKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<WikiSuggestionKind>($WikiSuggestionsTable.$converterkind);
  static const VerificationMeta _targetEntryIdMeta = const VerificationMeta(
    'targetEntryId',
  );
  @override
  late final GeneratedColumn<int> targetEntryId = GeneratedColumn<int>(
    'target_entry_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES wiki_entries (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _sourceEntryIdMeta = const VerificationMeta(
    'sourceEntryId',
  );
  @override
  late final GeneratedColumn<int> sourceEntryId = GeneratedColumn<int>(
    'source_entry_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES wiki_entries (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _candidateNameMeta = const VerificationMeta(
    'candidateName',
  );
  @override
  late final GeneratedColumn<String> candidateName = GeneratedColumn<String>(
    'candidate_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _normalizedCandidateMeta =
      const VerificationMeta('normalizedCandidate');
  @override
  late final GeneratedColumn<String> normalizedCandidate =
      GeneratedColumn<String>(
        'normalized_candidate',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _scoreMeta = const VerificationMeta('score');
  @override
  late final GeneratedColumn<double> score = GeneratedColumn<double>(
    'score',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _speakerIdMeta = const VerificationMeta(
    'speakerId',
  );
  @override
  late final GeneratedColumn<int> speakerId = GeneratedColumn<int>(
    'speaker_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES speakers (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _evidenceRecordingIdMeta =
      const VerificationMeta('evidenceRecordingId');
  @override
  late final GeneratedColumn<int> evidenceRecordingId = GeneratedColumn<int>(
    'evidence_recording_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES recordings (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _excerptMeta = const VerificationMeta(
    'excerpt',
  );
  @override
  late final GeneratedColumn<String> excerpt = GeneratedColumn<String>(
    'excerpt',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<WikiSuggestionStatus, String>
  status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  ).withConverter<WikiSuggestionStatus>($WikiSuggestionsTable.$converterstatus);
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _resolvedAtMeta = const VerificationMeta(
    'resolvedAt',
  );
  @override
  late final GeneratedColumn<int> resolvedAt = GeneratedColumn<int>(
    'resolved_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    targetEntryId,
    sourceEntryId,
    candidateName,
    normalizedCandidate,
    score,
    speakerId,
    evidenceRecordingId,
    excerpt,
    status,
    createdAt,
    resolvedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'wiki_suggestions';
  @override
  VerificationContext validateIntegrity(
    Insertable<WikiSuggestionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('target_entry_id')) {
      context.handle(
        _targetEntryIdMeta,
        targetEntryId.isAcceptableOrUnknown(
          data['target_entry_id']!,
          _targetEntryIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_targetEntryIdMeta);
    }
    if (data.containsKey('source_entry_id')) {
      context.handle(
        _sourceEntryIdMeta,
        sourceEntryId.isAcceptableOrUnknown(
          data['source_entry_id']!,
          _sourceEntryIdMeta,
        ),
      );
    }
    if (data.containsKey('candidate_name')) {
      context.handle(
        _candidateNameMeta,
        candidateName.isAcceptableOrUnknown(
          data['candidate_name']!,
          _candidateNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_candidateNameMeta);
    }
    if (data.containsKey('normalized_candidate')) {
      context.handle(
        _normalizedCandidateMeta,
        normalizedCandidate.isAcceptableOrUnknown(
          data['normalized_candidate']!,
          _normalizedCandidateMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_normalizedCandidateMeta);
    }
    if (data.containsKey('score')) {
      context.handle(
        _scoreMeta,
        score.isAcceptableOrUnknown(data['score']!, _scoreMeta),
      );
    } else if (isInserting) {
      context.missing(_scoreMeta);
    }
    if (data.containsKey('speaker_id')) {
      context.handle(
        _speakerIdMeta,
        speakerId.isAcceptableOrUnknown(data['speaker_id']!, _speakerIdMeta),
      );
    }
    if (data.containsKey('evidence_recording_id')) {
      context.handle(
        _evidenceRecordingIdMeta,
        evidenceRecordingId.isAcceptableOrUnknown(
          data['evidence_recording_id']!,
          _evidenceRecordingIdMeta,
        ),
      );
    }
    if (data.containsKey('excerpt')) {
      context.handle(
        _excerptMeta,
        excerpt.isAcceptableOrUnknown(data['excerpt']!, _excerptMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('resolved_at')) {
      context.handle(
        _resolvedAtMeta,
        resolvedAt.isAcceptableOrUnknown(data['resolved_at']!, _resolvedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  WikiSuggestionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WikiSuggestionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      kind: $WikiSuggestionsTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      targetEntryId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}target_entry_id'],
      )!,
      sourceEntryId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}source_entry_id'],
      ),
      candidateName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}candidate_name'],
      )!,
      normalizedCandidate: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}normalized_candidate'],
      )!,
      score: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}score'],
      )!,
      speakerId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}speaker_id'],
      ),
      evidenceRecordingId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}evidence_recording_id'],
      ),
      excerpt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}excerpt'],
      ),
      status: $WikiSuggestionsTable.$converterstatus.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}status'],
        )!,
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      resolvedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}resolved_at'],
      ),
    );
  }

  @override
  $WikiSuggestionsTable createAlias(String alias) {
    return $WikiSuggestionsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<WikiSuggestionKind, String, String> $converterkind =
      const EnumNameConverter<WikiSuggestionKind>(WikiSuggestionKind.values);
  static JsonTypeConverter2<WikiSuggestionStatus, String, String>
  $converterstatus = const EnumNameConverter<WikiSuggestionStatus>(
    WikiSuggestionStatus.values,
  );
}

class WikiSuggestionRow extends DataClass
    implements Insertable<WikiSuggestionRow> {
  final int id;
  final WikiSuggestionKind kind;

  /// The entry that would survive the merge.
  ///
  /// Two columns here point at `wiki_entries`, so both need an explicit
  /// [ReferenceName] — without them drift derives the same accessor name twice
  /// and silently drops the generated filters for both.
  final int targetEntryId;

  /// The entry that would be absorbed. Null for a [WikiSuggestionKind.speakerBinding].
  final int? sourceEntryId;

  /// The surface form that raised the question: `M.O.`
  final String candidateName;
  final String normalizedCandidate;

  /// How close the resolver thought they were. Shown to nobody; kept so a
  /// threshold change can be evaluated against questions already asked.
  final double score;
  final int? speakerId;

  /// Where the user can go to judge for themselves.
  ///
  /// `SET NULL` rather than cascade, because an answer outlives the recording
  /// that prompted it: purging one withdraws a question still open and keeps a
  /// *Different* without its quote (`RecordingEraser`).
  final int? evidenceRecordingId;
  final String? excerpt;

  /// Required rather than defaulted. A hard-coded `Constant('pending')` would
  /// survive a rename of [WikiSuggestionStatus.pending] and start writing a
  /// value nothing reads.
  final WikiSuggestionStatus status;
  final int createdAt;
  final int? resolvedAt;
  const WikiSuggestionRow({
    required this.id,
    required this.kind,
    required this.targetEntryId,
    this.sourceEntryId,
    required this.candidateName,
    required this.normalizedCandidate,
    required this.score,
    this.speakerId,
    this.evidenceRecordingId,
    this.excerpt,
    required this.status,
    required this.createdAt,
    this.resolvedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    {
      map['kind'] = Variable<String>(
        $WikiSuggestionsTable.$converterkind.toSql(kind),
      );
    }
    map['target_entry_id'] = Variable<int>(targetEntryId);
    if (!nullToAbsent || sourceEntryId != null) {
      map['source_entry_id'] = Variable<int>(sourceEntryId);
    }
    map['candidate_name'] = Variable<String>(candidateName);
    map['normalized_candidate'] = Variable<String>(normalizedCandidate);
    map['score'] = Variable<double>(score);
    if (!nullToAbsent || speakerId != null) {
      map['speaker_id'] = Variable<int>(speakerId);
    }
    if (!nullToAbsent || evidenceRecordingId != null) {
      map['evidence_recording_id'] = Variable<int>(evidenceRecordingId);
    }
    if (!nullToAbsent || excerpt != null) {
      map['excerpt'] = Variable<String>(excerpt);
    }
    {
      map['status'] = Variable<String>(
        $WikiSuggestionsTable.$converterstatus.toSql(status),
      );
    }
    map['created_at'] = Variable<int>(createdAt);
    if (!nullToAbsent || resolvedAt != null) {
      map['resolved_at'] = Variable<int>(resolvedAt);
    }
    return map;
  }

  WikiSuggestionsCompanion toCompanion(bool nullToAbsent) {
    return WikiSuggestionsCompanion(
      id: Value(id),
      kind: Value(kind),
      targetEntryId: Value(targetEntryId),
      sourceEntryId: sourceEntryId == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceEntryId),
      candidateName: Value(candidateName),
      normalizedCandidate: Value(normalizedCandidate),
      score: Value(score),
      speakerId: speakerId == null && nullToAbsent
          ? const Value.absent()
          : Value(speakerId),
      evidenceRecordingId: evidenceRecordingId == null && nullToAbsent
          ? const Value.absent()
          : Value(evidenceRecordingId),
      excerpt: excerpt == null && nullToAbsent
          ? const Value.absent()
          : Value(excerpt),
      status: Value(status),
      createdAt: Value(createdAt),
      resolvedAt: resolvedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(resolvedAt),
    );
  }

  factory WikiSuggestionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WikiSuggestionRow(
      id: serializer.fromJson<int>(json['id']),
      kind: $WikiSuggestionsTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      targetEntryId: serializer.fromJson<int>(json['targetEntryId']),
      sourceEntryId: serializer.fromJson<int?>(json['sourceEntryId']),
      candidateName: serializer.fromJson<String>(json['candidateName']),
      normalizedCandidate: serializer.fromJson<String>(
        json['normalizedCandidate'],
      ),
      score: serializer.fromJson<double>(json['score']),
      speakerId: serializer.fromJson<int?>(json['speakerId']),
      evidenceRecordingId: serializer.fromJson<int?>(
        json['evidenceRecordingId'],
      ),
      excerpt: serializer.fromJson<String?>(json['excerpt']),
      status: $WikiSuggestionsTable.$converterstatus.fromJson(
        serializer.fromJson<String>(json['status']),
      ),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      resolvedAt: serializer.fromJson<int?>(json['resolvedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'kind': serializer.toJson<String>(
        $WikiSuggestionsTable.$converterkind.toJson(kind),
      ),
      'targetEntryId': serializer.toJson<int>(targetEntryId),
      'sourceEntryId': serializer.toJson<int?>(sourceEntryId),
      'candidateName': serializer.toJson<String>(candidateName),
      'normalizedCandidate': serializer.toJson<String>(normalizedCandidate),
      'score': serializer.toJson<double>(score),
      'speakerId': serializer.toJson<int?>(speakerId),
      'evidenceRecordingId': serializer.toJson<int?>(evidenceRecordingId),
      'excerpt': serializer.toJson<String?>(excerpt),
      'status': serializer.toJson<String>(
        $WikiSuggestionsTable.$converterstatus.toJson(status),
      ),
      'createdAt': serializer.toJson<int>(createdAt),
      'resolvedAt': serializer.toJson<int?>(resolvedAt),
    };
  }

  WikiSuggestionRow copyWith({
    int? id,
    WikiSuggestionKind? kind,
    int? targetEntryId,
    Value<int?> sourceEntryId = const Value.absent(),
    String? candidateName,
    String? normalizedCandidate,
    double? score,
    Value<int?> speakerId = const Value.absent(),
    Value<int?> evidenceRecordingId = const Value.absent(),
    Value<String?> excerpt = const Value.absent(),
    WikiSuggestionStatus? status,
    int? createdAt,
    Value<int?> resolvedAt = const Value.absent(),
  }) => WikiSuggestionRow(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    targetEntryId: targetEntryId ?? this.targetEntryId,
    sourceEntryId: sourceEntryId.present
        ? sourceEntryId.value
        : this.sourceEntryId,
    candidateName: candidateName ?? this.candidateName,
    normalizedCandidate: normalizedCandidate ?? this.normalizedCandidate,
    score: score ?? this.score,
    speakerId: speakerId.present ? speakerId.value : this.speakerId,
    evidenceRecordingId: evidenceRecordingId.present
        ? evidenceRecordingId.value
        : this.evidenceRecordingId,
    excerpt: excerpt.present ? excerpt.value : this.excerpt,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
    resolvedAt: resolvedAt.present ? resolvedAt.value : this.resolvedAt,
  );
  WikiSuggestionRow copyWithCompanion(WikiSuggestionsCompanion data) {
    return WikiSuggestionRow(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      targetEntryId: data.targetEntryId.present
          ? data.targetEntryId.value
          : this.targetEntryId,
      sourceEntryId: data.sourceEntryId.present
          ? data.sourceEntryId.value
          : this.sourceEntryId,
      candidateName: data.candidateName.present
          ? data.candidateName.value
          : this.candidateName,
      normalizedCandidate: data.normalizedCandidate.present
          ? data.normalizedCandidate.value
          : this.normalizedCandidate,
      score: data.score.present ? data.score.value : this.score,
      speakerId: data.speakerId.present ? data.speakerId.value : this.speakerId,
      evidenceRecordingId: data.evidenceRecordingId.present
          ? data.evidenceRecordingId.value
          : this.evidenceRecordingId,
      excerpt: data.excerpt.present ? data.excerpt.value : this.excerpt,
      status: data.status.present ? data.status.value : this.status,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      resolvedAt: data.resolvedAt.present
          ? data.resolvedAt.value
          : this.resolvedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WikiSuggestionRow(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('targetEntryId: $targetEntryId, ')
          ..write('sourceEntryId: $sourceEntryId, ')
          ..write('candidateName: $candidateName, ')
          ..write('normalizedCandidate: $normalizedCandidate, ')
          ..write('score: $score, ')
          ..write('speakerId: $speakerId, ')
          ..write('evidenceRecordingId: $evidenceRecordingId, ')
          ..write('excerpt: $excerpt, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt, ')
          ..write('resolvedAt: $resolvedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    targetEntryId,
    sourceEntryId,
    candidateName,
    normalizedCandidate,
    score,
    speakerId,
    evidenceRecordingId,
    excerpt,
    status,
    createdAt,
    resolvedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WikiSuggestionRow &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.targetEntryId == this.targetEntryId &&
          other.sourceEntryId == this.sourceEntryId &&
          other.candidateName == this.candidateName &&
          other.normalizedCandidate == this.normalizedCandidate &&
          other.score == this.score &&
          other.speakerId == this.speakerId &&
          other.evidenceRecordingId == this.evidenceRecordingId &&
          other.excerpt == this.excerpt &&
          other.status == this.status &&
          other.createdAt == this.createdAt &&
          other.resolvedAt == this.resolvedAt);
}

class WikiSuggestionsCompanion extends UpdateCompanion<WikiSuggestionRow> {
  final Value<int> id;
  final Value<WikiSuggestionKind> kind;
  final Value<int> targetEntryId;
  final Value<int?> sourceEntryId;
  final Value<String> candidateName;
  final Value<String> normalizedCandidate;
  final Value<double> score;
  final Value<int?> speakerId;
  final Value<int?> evidenceRecordingId;
  final Value<String?> excerpt;
  final Value<WikiSuggestionStatus> status;
  final Value<int> createdAt;
  final Value<int?> resolvedAt;
  const WikiSuggestionsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.targetEntryId = const Value.absent(),
    this.sourceEntryId = const Value.absent(),
    this.candidateName = const Value.absent(),
    this.normalizedCandidate = const Value.absent(),
    this.score = const Value.absent(),
    this.speakerId = const Value.absent(),
    this.evidenceRecordingId = const Value.absent(),
    this.excerpt = const Value.absent(),
    this.status = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.resolvedAt = const Value.absent(),
  });
  WikiSuggestionsCompanion.insert({
    this.id = const Value.absent(),
    required WikiSuggestionKind kind,
    required int targetEntryId,
    this.sourceEntryId = const Value.absent(),
    required String candidateName,
    required String normalizedCandidate,
    required double score,
    this.speakerId = const Value.absent(),
    this.evidenceRecordingId = const Value.absent(),
    this.excerpt = const Value.absent(),
    required WikiSuggestionStatus status,
    required int createdAt,
    this.resolvedAt = const Value.absent(),
  }) : kind = Value(kind),
       targetEntryId = Value(targetEntryId),
       candidateName = Value(candidateName),
       normalizedCandidate = Value(normalizedCandidate),
       score = Value(score),
       status = Value(status),
       createdAt = Value(createdAt);
  static Insertable<WikiSuggestionRow> custom({
    Expression<int>? id,
    Expression<String>? kind,
    Expression<int>? targetEntryId,
    Expression<int>? sourceEntryId,
    Expression<String>? candidateName,
    Expression<String>? normalizedCandidate,
    Expression<double>? score,
    Expression<int>? speakerId,
    Expression<int>? evidenceRecordingId,
    Expression<String>? excerpt,
    Expression<String>? status,
    Expression<int>? createdAt,
    Expression<int>? resolvedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (targetEntryId != null) 'target_entry_id': targetEntryId,
      if (sourceEntryId != null) 'source_entry_id': sourceEntryId,
      if (candidateName != null) 'candidate_name': candidateName,
      if (normalizedCandidate != null)
        'normalized_candidate': normalizedCandidate,
      if (score != null) 'score': score,
      if (speakerId != null) 'speaker_id': speakerId,
      if (evidenceRecordingId != null)
        'evidence_recording_id': evidenceRecordingId,
      if (excerpt != null) 'excerpt': excerpt,
      if (status != null) 'status': status,
      if (createdAt != null) 'created_at': createdAt,
      if (resolvedAt != null) 'resolved_at': resolvedAt,
    });
  }

  WikiSuggestionsCompanion copyWith({
    Value<int>? id,
    Value<WikiSuggestionKind>? kind,
    Value<int>? targetEntryId,
    Value<int?>? sourceEntryId,
    Value<String>? candidateName,
    Value<String>? normalizedCandidate,
    Value<double>? score,
    Value<int?>? speakerId,
    Value<int?>? evidenceRecordingId,
    Value<String?>? excerpt,
    Value<WikiSuggestionStatus>? status,
    Value<int>? createdAt,
    Value<int?>? resolvedAt,
  }) {
    return WikiSuggestionsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      targetEntryId: targetEntryId ?? this.targetEntryId,
      sourceEntryId: sourceEntryId ?? this.sourceEntryId,
      candidateName: candidateName ?? this.candidateName,
      normalizedCandidate: normalizedCandidate ?? this.normalizedCandidate,
      score: score ?? this.score,
      speakerId: speakerId ?? this.speakerId,
      evidenceRecordingId: evidenceRecordingId ?? this.evidenceRecordingId,
      excerpt: excerpt ?? this.excerpt,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      resolvedAt: resolvedAt ?? this.resolvedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $WikiSuggestionsTable.$converterkind.toSql(kind.value),
      );
    }
    if (targetEntryId.present) {
      map['target_entry_id'] = Variable<int>(targetEntryId.value);
    }
    if (sourceEntryId.present) {
      map['source_entry_id'] = Variable<int>(sourceEntryId.value);
    }
    if (candidateName.present) {
      map['candidate_name'] = Variable<String>(candidateName.value);
    }
    if (normalizedCandidate.present) {
      map['normalized_candidate'] = Variable<String>(normalizedCandidate.value);
    }
    if (score.present) {
      map['score'] = Variable<double>(score.value);
    }
    if (speakerId.present) {
      map['speaker_id'] = Variable<int>(speakerId.value);
    }
    if (evidenceRecordingId.present) {
      map['evidence_recording_id'] = Variable<int>(evidenceRecordingId.value);
    }
    if (excerpt.present) {
      map['excerpt'] = Variable<String>(excerpt.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(
        $WikiSuggestionsTable.$converterstatus.toSql(status.value),
      );
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (resolvedAt.present) {
      map['resolved_at'] = Variable<int>(resolvedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WikiSuggestionsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('targetEntryId: $targetEntryId, ')
          ..write('sourceEntryId: $sourceEntryId, ')
          ..write('candidateName: $candidateName, ')
          ..write('normalizedCandidate: $normalizedCandidate, ')
          ..write('score: $score, ')
          ..write('speakerId: $speakerId, ')
          ..write('evidenceRecordingId: $evidenceRecordingId, ')
          ..write('excerpt: $excerpt, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt, ')
          ..write('resolvedAt: $resolvedAt')
          ..write(')'))
        .toString();
  }
}

class $AskThreadsTable extends AskThreads
    with TableInfo<$AskThreadsTable, AskThreadRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AskThreadsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, title, createdAt, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ask_threads';
  @override
  VerificationContext validateIntegrity(
    Insertable<AskThreadRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AskThreadRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AskThreadRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $AskThreadsTable createAlias(String alias) {
    return $AskThreadsTable(attachedDatabase, alias);
  }
}

class AskThreadRow extends DataClass implements Insertable<AskThreadRow> {
  final int id;
  final String title;
  final int createdAt;
  final int updatedAt;
  const AskThreadRow({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['title'] = Variable<String>(title);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  AskThreadsCompanion toCompanion(bool nullToAbsent) {
    return AskThreadsCompanion(
      id: Value(id),
      title: Value(title),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory AskThreadRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AskThreadRow(
      id: serializer.fromJson<int>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'title': serializer.toJson<String>(title),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  AskThreadRow copyWith({
    int? id,
    String? title,
    int? createdAt,
    int? updatedAt,
  }) => AskThreadRow(
    id: id ?? this.id,
    title: title ?? this.title,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  AskThreadRow copyWithCompanion(AskThreadsCompanion data) {
    return AskThreadRow(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AskThreadRow(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, title, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AskThreadRow &&
          other.id == this.id &&
          other.title == this.title &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class AskThreadsCompanion extends UpdateCompanion<AskThreadRow> {
  final Value<int> id;
  final Value<String> title;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  const AskThreadsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  AskThreadsCompanion.insert({
    this.id = const Value.absent(),
    required String title,
    required int createdAt,
    required int updatedAt,
  }) : title = Value(title),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<AskThreadRow> custom({
    Expression<int>? id,
    Expression<String>? title,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  AskThreadsCompanion copyWith({
    Value<int>? id,
    Value<String>? title,
    Value<int>? createdAt,
    Value<int>? updatedAt,
  }) {
    return AskThreadsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AskThreadsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $AskTurnsTable extends AskTurns
    with TableInfo<$AskTurnsTable, AskTurnRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AskTurnsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _threadIdMeta = const VerificationMeta(
    'threadId',
  );
  @override
  late final GeneratedColumn<int> threadId = GeneratedColumn<int>(
    'thread_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES ask_threads (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _questionMeta = const VerificationMeta(
    'question',
  );
  @override
  late final GeneratedColumn<String> question = GeneratedColumn<String>(
    'question',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _answerMeta = const VerificationMeta('answer');
  @override
  late final GeneratedColumn<String> answer = GeneratedColumn<String>(
    'answer',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _provenanceMeta = const VerificationMeta(
    'provenance',
  );
  @override
  late final GeneratedColumn<String> provenance = GeneratedColumn<String>(
    'provenance',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _offDeviceMeta = const VerificationMeta(
    'offDevice',
  );
  @override
  late final GeneratedColumn<bool> offDevice = GeneratedColumn<bool>(
    'off_device',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("off_device" IN (0, 1))',
    ),
  );
  static const VerificationMeta _noticeMeta = const VerificationMeta('notice');
  @override
  late final GeneratedColumn<String> notice = GeneratedColumn<String>(
    'notice',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _trailJsonMeta = const VerificationMeta(
    'trailJson',
  );
  @override
  late final GeneratedColumn<String> trailJson = GeneratedColumn<String>(
    'trail_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    threadId,
    position,
    question,
    answer,
    provenance,
    offDevice,
    notice,
    trailJson,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ask_turns';
  @override
  VerificationContext validateIntegrity(
    Insertable<AskTurnRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('thread_id')) {
      context.handle(
        _threadIdMeta,
        threadId.isAcceptableOrUnknown(data['thread_id']!, _threadIdMeta),
      );
    } else if (isInserting) {
      context.missing(_threadIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('question')) {
      context.handle(
        _questionMeta,
        question.isAcceptableOrUnknown(data['question']!, _questionMeta),
      );
    } else if (isInserting) {
      context.missing(_questionMeta);
    }
    if (data.containsKey('answer')) {
      context.handle(
        _answerMeta,
        answer.isAcceptableOrUnknown(data['answer']!, _answerMeta),
      );
    } else if (isInserting) {
      context.missing(_answerMeta);
    }
    if (data.containsKey('provenance')) {
      context.handle(
        _provenanceMeta,
        provenance.isAcceptableOrUnknown(data['provenance']!, _provenanceMeta),
      );
    } else if (isInserting) {
      context.missing(_provenanceMeta);
    }
    if (data.containsKey('off_device')) {
      context.handle(
        _offDeviceMeta,
        offDevice.isAcceptableOrUnknown(data['off_device']!, _offDeviceMeta),
      );
    } else if (isInserting) {
      context.missing(_offDeviceMeta);
    }
    if (data.containsKey('notice')) {
      context.handle(
        _noticeMeta,
        notice.isAcceptableOrUnknown(data['notice']!, _noticeMeta),
      );
    }
    if (data.containsKey('trail_json')) {
      context.handle(
        _trailJsonMeta,
        trailJson.isAcceptableOrUnknown(data['trail_json']!, _trailJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_trailJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AskTurnRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AskTurnRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      threadId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}thread_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      question: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}question'],
      )!,
      answer: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}answer'],
      )!,
      provenance: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}provenance'],
      )!,
      offDevice: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}off_device'],
      )!,
      notice: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notice'],
      ),
      trailJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}trail_json'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $AskTurnsTable createAlias(String alias) {
    return $AskTurnsTable(attachedDatabase, alias);
  }
}

class AskTurnRow extends DataClass implements Insertable<AskTurnRow> {
  final int id;
  final int threadId;

  /// 0 for the question that started the thread.
  final int position;
  final String question;
  final String answer;
  final String provenance;
  final bool offDevice;

  /// "Stopped", "Stopped after 15 steps" — shown beside the answer.
  final String? notice;

  /// The steps it took, as `[{summary, output, isError}]`. Kept because an
  /// answer without its working is one the user can no longer audit.
  final String trailJson;
  final int createdAt;
  const AskTurnRow({
    required this.id,
    required this.threadId,
    required this.position,
    required this.question,
    required this.answer,
    required this.provenance,
    required this.offDevice,
    this.notice,
    required this.trailJson,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['thread_id'] = Variable<int>(threadId);
    map['position'] = Variable<int>(position);
    map['question'] = Variable<String>(question);
    map['answer'] = Variable<String>(answer);
    map['provenance'] = Variable<String>(provenance);
    map['off_device'] = Variable<bool>(offDevice);
    if (!nullToAbsent || notice != null) {
      map['notice'] = Variable<String>(notice);
    }
    map['trail_json'] = Variable<String>(trailJson);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  AskTurnsCompanion toCompanion(bool nullToAbsent) {
    return AskTurnsCompanion(
      id: Value(id),
      threadId: Value(threadId),
      position: Value(position),
      question: Value(question),
      answer: Value(answer),
      provenance: Value(provenance),
      offDevice: Value(offDevice),
      notice: notice == null && nullToAbsent
          ? const Value.absent()
          : Value(notice),
      trailJson: Value(trailJson),
      createdAt: Value(createdAt),
    );
  }

  factory AskTurnRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AskTurnRow(
      id: serializer.fromJson<int>(json['id']),
      threadId: serializer.fromJson<int>(json['threadId']),
      position: serializer.fromJson<int>(json['position']),
      question: serializer.fromJson<String>(json['question']),
      answer: serializer.fromJson<String>(json['answer']),
      provenance: serializer.fromJson<String>(json['provenance']),
      offDevice: serializer.fromJson<bool>(json['offDevice']),
      notice: serializer.fromJson<String?>(json['notice']),
      trailJson: serializer.fromJson<String>(json['trailJson']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'threadId': serializer.toJson<int>(threadId),
      'position': serializer.toJson<int>(position),
      'question': serializer.toJson<String>(question),
      'answer': serializer.toJson<String>(answer),
      'provenance': serializer.toJson<String>(provenance),
      'offDevice': serializer.toJson<bool>(offDevice),
      'notice': serializer.toJson<String?>(notice),
      'trailJson': serializer.toJson<String>(trailJson),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  AskTurnRow copyWith({
    int? id,
    int? threadId,
    int? position,
    String? question,
    String? answer,
    String? provenance,
    bool? offDevice,
    Value<String?> notice = const Value.absent(),
    String? trailJson,
    int? createdAt,
  }) => AskTurnRow(
    id: id ?? this.id,
    threadId: threadId ?? this.threadId,
    position: position ?? this.position,
    question: question ?? this.question,
    answer: answer ?? this.answer,
    provenance: provenance ?? this.provenance,
    offDevice: offDevice ?? this.offDevice,
    notice: notice.present ? notice.value : this.notice,
    trailJson: trailJson ?? this.trailJson,
    createdAt: createdAt ?? this.createdAt,
  );
  AskTurnRow copyWithCompanion(AskTurnsCompanion data) {
    return AskTurnRow(
      id: data.id.present ? data.id.value : this.id,
      threadId: data.threadId.present ? data.threadId.value : this.threadId,
      position: data.position.present ? data.position.value : this.position,
      question: data.question.present ? data.question.value : this.question,
      answer: data.answer.present ? data.answer.value : this.answer,
      provenance: data.provenance.present
          ? data.provenance.value
          : this.provenance,
      offDevice: data.offDevice.present ? data.offDevice.value : this.offDevice,
      notice: data.notice.present ? data.notice.value : this.notice,
      trailJson: data.trailJson.present ? data.trailJson.value : this.trailJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AskTurnRow(')
          ..write('id: $id, ')
          ..write('threadId: $threadId, ')
          ..write('position: $position, ')
          ..write('question: $question, ')
          ..write('answer: $answer, ')
          ..write('provenance: $provenance, ')
          ..write('offDevice: $offDevice, ')
          ..write('notice: $notice, ')
          ..write('trailJson: $trailJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    threadId,
    position,
    question,
    answer,
    provenance,
    offDevice,
    notice,
    trailJson,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AskTurnRow &&
          other.id == this.id &&
          other.threadId == this.threadId &&
          other.position == this.position &&
          other.question == this.question &&
          other.answer == this.answer &&
          other.provenance == this.provenance &&
          other.offDevice == this.offDevice &&
          other.notice == this.notice &&
          other.trailJson == this.trailJson &&
          other.createdAt == this.createdAt);
}

class AskTurnsCompanion extends UpdateCompanion<AskTurnRow> {
  final Value<int> id;
  final Value<int> threadId;
  final Value<int> position;
  final Value<String> question;
  final Value<String> answer;
  final Value<String> provenance;
  final Value<bool> offDevice;
  final Value<String?> notice;
  final Value<String> trailJson;
  final Value<int> createdAt;
  const AskTurnsCompanion({
    this.id = const Value.absent(),
    this.threadId = const Value.absent(),
    this.position = const Value.absent(),
    this.question = const Value.absent(),
    this.answer = const Value.absent(),
    this.provenance = const Value.absent(),
    this.offDevice = const Value.absent(),
    this.notice = const Value.absent(),
    this.trailJson = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  AskTurnsCompanion.insert({
    this.id = const Value.absent(),
    required int threadId,
    required int position,
    required String question,
    required String answer,
    required String provenance,
    required bool offDevice,
    this.notice = const Value.absent(),
    required String trailJson,
    required int createdAt,
  }) : threadId = Value(threadId),
       position = Value(position),
       question = Value(question),
       answer = Value(answer),
       provenance = Value(provenance),
       offDevice = Value(offDevice),
       trailJson = Value(trailJson),
       createdAt = Value(createdAt);
  static Insertable<AskTurnRow> custom({
    Expression<int>? id,
    Expression<int>? threadId,
    Expression<int>? position,
    Expression<String>? question,
    Expression<String>? answer,
    Expression<String>? provenance,
    Expression<bool>? offDevice,
    Expression<String>? notice,
    Expression<String>? trailJson,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (threadId != null) 'thread_id': threadId,
      if (position != null) 'position': position,
      if (question != null) 'question': question,
      if (answer != null) 'answer': answer,
      if (provenance != null) 'provenance': provenance,
      if (offDevice != null) 'off_device': offDevice,
      if (notice != null) 'notice': notice,
      if (trailJson != null) 'trail_json': trailJson,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  AskTurnsCompanion copyWith({
    Value<int>? id,
    Value<int>? threadId,
    Value<int>? position,
    Value<String>? question,
    Value<String>? answer,
    Value<String>? provenance,
    Value<bool>? offDevice,
    Value<String?>? notice,
    Value<String>? trailJson,
    Value<int>? createdAt,
  }) {
    return AskTurnsCompanion(
      id: id ?? this.id,
      threadId: threadId ?? this.threadId,
      position: position ?? this.position,
      question: question ?? this.question,
      answer: answer ?? this.answer,
      provenance: provenance ?? this.provenance,
      offDevice: offDevice ?? this.offDevice,
      notice: notice ?? this.notice,
      trailJson: trailJson ?? this.trailJson,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (threadId.present) {
      map['thread_id'] = Variable<int>(threadId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (question.present) {
      map['question'] = Variable<String>(question.value);
    }
    if (answer.present) {
      map['answer'] = Variable<String>(answer.value);
    }
    if (provenance.present) {
      map['provenance'] = Variable<String>(provenance.value);
    }
    if (offDevice.present) {
      map['off_device'] = Variable<bool>(offDevice.value);
    }
    if (notice.present) {
      map['notice'] = Variable<String>(notice.value);
    }
    if (trailJson.present) {
      map['trail_json'] = Variable<String>(trailJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AskTurnsCompanion(')
          ..write('id: $id, ')
          ..write('threadId: $threadId, ')
          ..write('position: $position, ')
          ..write('question: $question, ')
          ..write('answer: $answer, ')
          ..write('provenance: $provenance, ')
          ..write('offDevice: $offDevice, ')
          ..write('notice: $notice, ')
          ..write('trailJson: $trailJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $PassageEmbeddingsTable extends PassageEmbeddings
    with TableInfo<$PassageEmbeddingsTable, PassageEmbeddingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PassageEmbeddingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _recordingIdMeta = const VerificationMeta(
    'recordingId',
  );
  @override
  late final GeneratedColumn<int> recordingId = GeneratedColumn<int>(
    'recording_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES recordings (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _noteIdMeta = const VerificationMeta('noteId');
  @override
  late final GeneratedColumn<int> noteId = GeneratedColumn<int>(
    'note_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES notes (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _segmentFromMeta = const VerificationMeta(
    'segmentFrom',
  );
  @override
  late final GeneratedColumn<int> segmentFrom = GeneratedColumn<int>(
    'segment_from',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _segmentToMeta = const VerificationMeta(
    'segmentTo',
  );
  @override
  late final GeneratedColumn<int> segmentTo = GeneratedColumn<int>(
    'segment_to',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _vectorMeta = const VerificationMeta('vector');
  @override
  late final GeneratedColumn<Uint8List> vector = GeneratedColumn<Uint8List>(
    'vector',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dimMeta = const VerificationMeta('dim');
  @override
  late final GeneratedColumn<int> dim = GeneratedColumn<int>(
    'dim',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelIdMeta = const VerificationMeta(
    'modelId',
  );
  @override
  late final GeneratedColumn<String> modelId = GeneratedColumn<String>(
    'model_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    recordingId,
    noteId,
    segmentFrom,
    segmentTo,
    startMs,
    endMs,
    vector,
    dim,
    modelId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'passage_embeddings';
  @override
  VerificationContext validateIntegrity(
    Insertable<PassageEmbeddingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('recording_id')) {
      context.handle(
        _recordingIdMeta,
        recordingId.isAcceptableOrUnknown(
          data['recording_id']!,
          _recordingIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_recordingIdMeta);
    }
    if (data.containsKey('note_id')) {
      context.handle(
        _noteIdMeta,
        noteId.isAcceptableOrUnknown(data['note_id']!, _noteIdMeta),
      );
    }
    if (data.containsKey('segment_from')) {
      context.handle(
        _segmentFromMeta,
        segmentFrom.isAcceptableOrUnknown(
          data['segment_from']!,
          _segmentFromMeta,
        ),
      );
    }
    if (data.containsKey('segment_to')) {
      context.handle(
        _segmentToMeta,
        segmentTo.isAcceptableOrUnknown(data['segment_to']!, _segmentToMeta),
      );
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    }
    if (data.containsKey('vector')) {
      context.handle(
        _vectorMeta,
        vector.isAcceptableOrUnknown(data['vector']!, _vectorMeta),
      );
    } else if (isInserting) {
      context.missing(_vectorMeta);
    }
    if (data.containsKey('dim')) {
      context.handle(
        _dimMeta,
        dim.isAcceptableOrUnknown(data['dim']!, _dimMeta),
      );
    } else if (isInserting) {
      context.missing(_dimMeta);
    }
    if (data.containsKey('model_id')) {
      context.handle(
        _modelIdMeta,
        modelId.isAcceptableOrUnknown(data['model_id']!, _modelIdMeta),
      );
    } else if (isInserting) {
      context.missing(_modelIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PassageEmbeddingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PassageEmbeddingRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      recordingId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recording_id'],
      )!,
      noteId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}note_id'],
      ),
      segmentFrom: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}segment_from'],
      ),
      segmentTo: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}segment_to'],
      ),
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
      vector: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}vector'],
      )!,
      dim: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}dim'],
      )!,
      modelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PassageEmbeddingsTable createAlias(String alias) {
    return $PassageEmbeddingsTable(attachedDatabase, alias);
  }
}

class PassageEmbeddingRow extends DataClass
    implements Insertable<PassageEmbeddingRow> {
  final int id;
  final int recordingId;

  /// Set when the passage is a note rather than transcript.
  final int? noteId;

  /// The first and last segment of the passage, inclusive. Null for a note.
  ///
  /// Ids, not `idx`: a hit is resolved to document lines by segment id, which
  /// is what the rendered document's anchors carry. Plain integers rather than
  /// foreign keys — a re-transcription replaces segments and re-queues the
  /// recording, and its passages are replaced in the same transaction.
  final int? segmentFrom;
  final int? segmentTo;
  final int startMs;
  final int endMs;

  /// Float32, little-endian, already truncated and re-normalised
  /// (`toStoredVector`), so a dot product is a cosine.
  final Uint8List vector;
  final int dim;

  /// The vector space that made [vector]: the catalog id and the revision of
  /// what was embedded (`ModelSpec.embeddingSpace`), e.g.
  /// `embeddinggemma-300m-q8-0~r1`.
  final String modelId;
  final int createdAt;
  const PassageEmbeddingRow({
    required this.id,
    required this.recordingId,
    this.noteId,
    this.segmentFrom,
    this.segmentTo,
    required this.startMs,
    required this.endMs,
    required this.vector,
    required this.dim,
    required this.modelId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['recording_id'] = Variable<int>(recordingId);
    if (!nullToAbsent || noteId != null) {
      map['note_id'] = Variable<int>(noteId);
    }
    if (!nullToAbsent || segmentFrom != null) {
      map['segment_from'] = Variable<int>(segmentFrom);
    }
    if (!nullToAbsent || segmentTo != null) {
      map['segment_to'] = Variable<int>(segmentTo);
    }
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    map['vector'] = Variable<Uint8List>(vector);
    map['dim'] = Variable<int>(dim);
    map['model_id'] = Variable<String>(modelId);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  PassageEmbeddingsCompanion toCompanion(bool nullToAbsent) {
    return PassageEmbeddingsCompanion(
      id: Value(id),
      recordingId: Value(recordingId),
      noteId: noteId == null && nullToAbsent
          ? const Value.absent()
          : Value(noteId),
      segmentFrom: segmentFrom == null && nullToAbsent
          ? const Value.absent()
          : Value(segmentFrom),
      segmentTo: segmentTo == null && nullToAbsent
          ? const Value.absent()
          : Value(segmentTo),
      startMs: Value(startMs),
      endMs: Value(endMs),
      vector: Value(vector),
      dim: Value(dim),
      modelId: Value(modelId),
      createdAt: Value(createdAt),
    );
  }

  factory PassageEmbeddingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PassageEmbeddingRow(
      id: serializer.fromJson<int>(json['id']),
      recordingId: serializer.fromJson<int>(json['recordingId']),
      noteId: serializer.fromJson<int?>(json['noteId']),
      segmentFrom: serializer.fromJson<int?>(json['segmentFrom']),
      segmentTo: serializer.fromJson<int?>(json['segmentTo']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
      vector: serializer.fromJson<Uint8List>(json['vector']),
      dim: serializer.fromJson<int>(json['dim']),
      modelId: serializer.fromJson<String>(json['modelId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'recordingId': serializer.toJson<int>(recordingId),
      'noteId': serializer.toJson<int?>(noteId),
      'segmentFrom': serializer.toJson<int?>(segmentFrom),
      'segmentTo': serializer.toJson<int?>(segmentTo),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
      'vector': serializer.toJson<Uint8List>(vector),
      'dim': serializer.toJson<int>(dim),
      'modelId': serializer.toJson<String>(modelId),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  PassageEmbeddingRow copyWith({
    int? id,
    int? recordingId,
    Value<int?> noteId = const Value.absent(),
    Value<int?> segmentFrom = const Value.absent(),
    Value<int?> segmentTo = const Value.absent(),
    int? startMs,
    int? endMs,
    Uint8List? vector,
    int? dim,
    String? modelId,
    int? createdAt,
  }) => PassageEmbeddingRow(
    id: id ?? this.id,
    recordingId: recordingId ?? this.recordingId,
    noteId: noteId.present ? noteId.value : this.noteId,
    segmentFrom: segmentFrom.present ? segmentFrom.value : this.segmentFrom,
    segmentTo: segmentTo.present ? segmentTo.value : this.segmentTo,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    vector: vector ?? this.vector,
    dim: dim ?? this.dim,
    modelId: modelId ?? this.modelId,
    createdAt: createdAt ?? this.createdAt,
  );
  PassageEmbeddingRow copyWithCompanion(PassageEmbeddingsCompanion data) {
    return PassageEmbeddingRow(
      id: data.id.present ? data.id.value : this.id,
      recordingId: data.recordingId.present
          ? data.recordingId.value
          : this.recordingId,
      noteId: data.noteId.present ? data.noteId.value : this.noteId,
      segmentFrom: data.segmentFrom.present
          ? data.segmentFrom.value
          : this.segmentFrom,
      segmentTo: data.segmentTo.present ? data.segmentTo.value : this.segmentTo,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
      vector: data.vector.present ? data.vector.value : this.vector,
      dim: data.dim.present ? data.dim.value : this.dim,
      modelId: data.modelId.present ? data.modelId.value : this.modelId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PassageEmbeddingRow(')
          ..write('id: $id, ')
          ..write('recordingId: $recordingId, ')
          ..write('noteId: $noteId, ')
          ..write('segmentFrom: $segmentFrom, ')
          ..write('segmentTo: $segmentTo, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('vector: $vector, ')
          ..write('dim: $dim, ')
          ..write('modelId: $modelId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    recordingId,
    noteId,
    segmentFrom,
    segmentTo,
    startMs,
    endMs,
    $driftBlobEquality.hash(vector),
    dim,
    modelId,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PassageEmbeddingRow &&
          other.id == this.id &&
          other.recordingId == this.recordingId &&
          other.noteId == this.noteId &&
          other.segmentFrom == this.segmentFrom &&
          other.segmentTo == this.segmentTo &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs &&
          $driftBlobEquality.equals(other.vector, this.vector) &&
          other.dim == this.dim &&
          other.modelId == this.modelId &&
          other.createdAt == this.createdAt);
}

class PassageEmbeddingsCompanion extends UpdateCompanion<PassageEmbeddingRow> {
  final Value<int> id;
  final Value<int> recordingId;
  final Value<int?> noteId;
  final Value<int?> segmentFrom;
  final Value<int?> segmentTo;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<Uint8List> vector;
  final Value<int> dim;
  final Value<String> modelId;
  final Value<int> createdAt;
  const PassageEmbeddingsCompanion({
    this.id = const Value.absent(),
    this.recordingId = const Value.absent(),
    this.noteId = const Value.absent(),
    this.segmentFrom = const Value.absent(),
    this.segmentTo = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.vector = const Value.absent(),
    this.dim = const Value.absent(),
    this.modelId = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  PassageEmbeddingsCompanion.insert({
    this.id = const Value.absent(),
    required int recordingId,
    this.noteId = const Value.absent(),
    this.segmentFrom = const Value.absent(),
    this.segmentTo = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    required Uint8List vector,
    required int dim,
    required String modelId,
    required int createdAt,
  }) : recordingId = Value(recordingId),
       vector = Value(vector),
       dim = Value(dim),
       modelId = Value(modelId),
       createdAt = Value(createdAt);
  static Insertable<PassageEmbeddingRow> custom({
    Expression<int>? id,
    Expression<int>? recordingId,
    Expression<int>? noteId,
    Expression<int>? segmentFrom,
    Expression<int>? segmentTo,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<Uint8List>? vector,
    Expression<int>? dim,
    Expression<String>? modelId,
    Expression<int>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (recordingId != null) 'recording_id': recordingId,
      if (noteId != null) 'note_id': noteId,
      if (segmentFrom != null) 'segment_from': segmentFrom,
      if (segmentTo != null) 'segment_to': segmentTo,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (vector != null) 'vector': vector,
      if (dim != null) 'dim': dim,
      if (modelId != null) 'model_id': modelId,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  PassageEmbeddingsCompanion copyWith({
    Value<int>? id,
    Value<int>? recordingId,
    Value<int?>? noteId,
    Value<int?>? segmentFrom,
    Value<int?>? segmentTo,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<Uint8List>? vector,
    Value<int>? dim,
    Value<String>? modelId,
    Value<int>? createdAt,
  }) {
    return PassageEmbeddingsCompanion(
      id: id ?? this.id,
      recordingId: recordingId ?? this.recordingId,
      noteId: noteId ?? this.noteId,
      segmentFrom: segmentFrom ?? this.segmentFrom,
      segmentTo: segmentTo ?? this.segmentTo,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      vector: vector ?? this.vector,
      dim: dim ?? this.dim,
      modelId: modelId ?? this.modelId,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (recordingId.present) {
      map['recording_id'] = Variable<int>(recordingId.value);
    }
    if (noteId.present) {
      map['note_id'] = Variable<int>(noteId.value);
    }
    if (segmentFrom.present) {
      map['segment_from'] = Variable<int>(segmentFrom.value);
    }
    if (segmentTo.present) {
      map['segment_to'] = Variable<int>(segmentTo.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (vector.present) {
      map['vector'] = Variable<Uint8List>(vector.value);
    }
    if (dim.present) {
      map['dim'] = Variable<int>(dim.value);
    }
    if (modelId.present) {
      map['model_id'] = Variable<String>(modelId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PassageEmbeddingsCompanion(')
          ..write('id: $id, ')
          ..write('recordingId: $recordingId, ')
          ..write('noteId: $noteId, ')
          ..write('segmentFrom: $segmentFrom, ')
          ..write('segmentTo: $segmentTo, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('vector: $vector, ')
          ..write('dim: $dim, ')
          ..write('modelId: $modelId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $DoneToDosTable extends DoneToDos
    with TableInfo<$DoneToDosTable, DoneToDoRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DoneToDosTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _recordingIdMeta = const VerificationMeta(
    'recordingId',
  );
  @override
  late final GeneratedColumn<int> recordingId = GeneratedColumn<int>(
    'recording_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES recordings (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _lineKeyMeta = const VerificationMeta(
    'lineKey',
  );
  @override
  late final GeneratedColumn<String> lineKey = GeneratedColumn<String>(
    'line_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _doneAtMeta = const VerificationMeta('doneAt');
  @override
  late final GeneratedColumn<int> doneAt = GeneratedColumn<int>(
    'done_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [recordingId, lineKey, doneAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'done_to_dos';
  @override
  VerificationContext validateIntegrity(
    Insertable<DoneToDoRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('recording_id')) {
      context.handle(
        _recordingIdMeta,
        recordingId.isAcceptableOrUnknown(
          data['recording_id']!,
          _recordingIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_recordingIdMeta);
    }
    if (data.containsKey('line_key')) {
      context.handle(
        _lineKeyMeta,
        lineKey.isAcceptableOrUnknown(data['line_key']!, _lineKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_lineKeyMeta);
    }
    if (data.containsKey('done_at')) {
      context.handle(
        _doneAtMeta,
        doneAt.isAcceptableOrUnknown(data['done_at']!, _doneAtMeta),
      );
    } else if (isInserting) {
      context.missing(_doneAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {recordingId, lineKey};
  @override
  DoneToDoRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DoneToDoRow(
      recordingId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}recording_id'],
      )!,
      lineKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}line_key'],
      )!,
      doneAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}done_at'],
      )!,
    );
  }

  @override
  $DoneToDosTable createAlias(String alias) {
    return $DoneToDosTable(attachedDatabase, alias);
  }
}

class DoneToDoRow extends DataClass implements Insertable<DoneToDoRow> {
  final int recordingId;

  /// `toDoLineKey` of the line. Never the line as written.
  final String lineKey;
  final int doneAt;
  const DoneToDoRow({
    required this.recordingId,
    required this.lineKey,
    required this.doneAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['recording_id'] = Variable<int>(recordingId);
    map['line_key'] = Variable<String>(lineKey);
    map['done_at'] = Variable<int>(doneAt);
    return map;
  }

  DoneToDosCompanion toCompanion(bool nullToAbsent) {
    return DoneToDosCompanion(
      recordingId: Value(recordingId),
      lineKey: Value(lineKey),
      doneAt: Value(doneAt),
    );
  }

  factory DoneToDoRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DoneToDoRow(
      recordingId: serializer.fromJson<int>(json['recordingId']),
      lineKey: serializer.fromJson<String>(json['lineKey']),
      doneAt: serializer.fromJson<int>(json['doneAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'recordingId': serializer.toJson<int>(recordingId),
      'lineKey': serializer.toJson<String>(lineKey),
      'doneAt': serializer.toJson<int>(doneAt),
    };
  }

  DoneToDoRow copyWith({int? recordingId, String? lineKey, int? doneAt}) =>
      DoneToDoRow(
        recordingId: recordingId ?? this.recordingId,
        lineKey: lineKey ?? this.lineKey,
        doneAt: doneAt ?? this.doneAt,
      );
  DoneToDoRow copyWithCompanion(DoneToDosCompanion data) {
    return DoneToDoRow(
      recordingId: data.recordingId.present
          ? data.recordingId.value
          : this.recordingId,
      lineKey: data.lineKey.present ? data.lineKey.value : this.lineKey,
      doneAt: data.doneAt.present ? data.doneAt.value : this.doneAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DoneToDoRow(')
          ..write('recordingId: $recordingId, ')
          ..write('lineKey: $lineKey, ')
          ..write('doneAt: $doneAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(recordingId, lineKey, doneAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DoneToDoRow &&
          other.recordingId == this.recordingId &&
          other.lineKey == this.lineKey &&
          other.doneAt == this.doneAt);
}

class DoneToDosCompanion extends UpdateCompanion<DoneToDoRow> {
  final Value<int> recordingId;
  final Value<String> lineKey;
  final Value<int> doneAt;
  final Value<int> rowid;
  const DoneToDosCompanion({
    this.recordingId = const Value.absent(),
    this.lineKey = const Value.absent(),
    this.doneAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DoneToDosCompanion.insert({
    required int recordingId,
    required String lineKey,
    required int doneAt,
    this.rowid = const Value.absent(),
  }) : recordingId = Value(recordingId),
       lineKey = Value(lineKey),
       doneAt = Value(doneAt);
  static Insertable<DoneToDoRow> custom({
    Expression<int>? recordingId,
    Expression<String>? lineKey,
    Expression<int>? doneAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (recordingId != null) 'recording_id': recordingId,
      if (lineKey != null) 'line_key': lineKey,
      if (doneAt != null) 'done_at': doneAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DoneToDosCompanion copyWith({
    Value<int>? recordingId,
    Value<String>? lineKey,
    Value<int>? doneAt,
    Value<int>? rowid,
  }) {
    return DoneToDosCompanion(
      recordingId: recordingId ?? this.recordingId,
      lineKey: lineKey ?? this.lineKey,
      doneAt: doneAt ?? this.doneAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (recordingId.present) {
      map['recording_id'] = Variable<int>(recordingId.value);
    }
    if (lineKey.present) {
      map['line_key'] = Variable<String>(lineKey.value);
    }
    if (doneAt.present) {
      map['done_at'] = Variable<int>(doneAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DoneToDosCompanion(')
          ..write('recordingId: $recordingId, ')
          ..write('lineKey: $lineKey, ')
          ..write('doneAt: $doneAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $RecordingsTable recordings = $RecordingsTable(this);
  late final $SpeakersTable speakers = $SpeakersTable(this);
  late final $TranscriptSegmentsTable transcriptSegments =
      $TranscriptSegmentsTable(this);
  late final Trigger embedSegmentsAi = Trigger(
    'CREATE TRIGGER embed_segments_ai AFTER INSERT ON transcript_segments BEGIN UPDATE recordings SET embedded_at = NULL WHERE id = new.recording_id AND embedded_at IS NOT NULL; END',
    'embed_segments_ai',
  );
  late final Trigger embedSegmentsAd = Trigger(
    'CREATE TRIGGER embed_segments_ad AFTER DELETE ON transcript_segments BEGIN UPDATE recordings SET embedded_at = NULL WHERE id = old.recording_id AND embedded_at IS NOT NULL; END',
    'embed_segments_ad',
  );
  late final Trigger embedSegmentsAu = Trigger(
    'CREATE TRIGGER embed_segments_au AFTER UPDATE OF raw_text, cleaned_text ON transcript_segments BEGIN UPDATE recordings SET embedded_at = NULL WHERE id = new.recording_id AND embedded_at IS NOT NULL; END',
    'embed_segments_au',
  );
  late final $NotesTable notes = $NotesTable(this);
  late final Trigger embedNotesAi = Trigger(
    'CREATE TRIGGER embed_notes_ai AFTER INSERT ON notes WHEN new.recording_id IS NOT NULL BEGIN UPDATE recordings SET embedded_at = NULL WHERE id = new.recording_id AND embedded_at IS NOT NULL; END',
    'embed_notes_ai',
  );
  late final Trigger embedNotesAd = Trigger(
    'CREATE TRIGGER embed_notes_ad AFTER DELETE ON notes WHEN old.recording_id IS NOT NULL BEGIN UPDATE recordings SET embedded_at = NULL WHERE id = old.recording_id AND embedded_at IS NOT NULL; END',
    'embed_notes_ad',
  );
  late final Trigger embedNotesAu = Trigger(
    'CREATE TRIGGER embed_notes_au AFTER UPDATE OF title, body ON notes WHEN new.recording_id IS NOT NULL BEGIN UPDATE recordings SET embedded_at = NULL WHERE id = new.recording_id AND embedded_at IS NOT NULL; END',
    'embed_notes_au',
  );
  late final Trigger embedRecordingsTitle = Trigger(
    'CREATE TRIGGER embed_recordings_title AFTER UPDATE OF title ON recordings BEGIN UPDATE recordings SET embedded_at = NULL WHERE id = new.id AND embedded_at IS NOT NULL; END',
    'embed_recordings_title',
  );
  late final Index segmentsRecordingIdx = Index(
    'segments_recording_idx',
    'CREATE INDEX segments_recording_idx ON transcript_segments (recording_id, idx)',
  );
  late final Index segmentsRecordingStart = Index(
    'segments_recording_start',
    'CREATE INDEX segments_recording_start ON transcript_segments (recording_id, start_ms)',
  );
  late final Index segmentsSpeaker = Index(
    'segments_speaker',
    'CREATE INDEX segments_speaker ON transcript_segments (speaker_id)',
  );
  late final Index recordingsStartedAt = Index(
    'recordings_started_at',
    'CREATE INDEX recordings_started_at ON recordings (started_at DESC) WHERE deleted_at IS NULL',
  );
  late final Index notesRecordingKind = Index(
    'notes_recording_kind',
    'CREATE INDEX notes_recording_kind ON notes (recording_id, kind)',
  );
  late final SegmentContent segmentContent = SegmentContent(this);
  late final SegmentSearch segmentSearch = SegmentSearch(this);
  late final NoteContent noteContent = NoteContent(this);
  late final NoteSearch noteSearch = NoteSearch(this);
  late final $WikiEntriesTable wikiEntries = $WikiEntriesTable(this);
  late final WikiContent wikiContent = WikiContent(this);
  late final WikiSearch wikiSearch = WikiSearch(this);
  late final AliasSearch aliasSearch = AliasSearch(this);
  late final Trigger segmentsAi = Trigger(
    'CREATE TRIGGER segments_ai AFTER INSERT ON transcript_segments BEGIN INSERT INTO segment_search ("rowid", body) VALUES (new.id, coalesce(new.cleaned_text, new.raw_text)); END',
    'segments_ai',
  );
  late final Trigger segmentsAd = Trigger(
    'CREATE TRIGGER segments_ad AFTER DELETE ON transcript_segments BEGIN INSERT INTO segment_search (segment_search, "rowid", body) VALUES (\'delete\', old.id, coalesce(old.cleaned_text, old.raw_text)); END',
    'segments_ad',
  );
  late final Trigger segmentsAu = Trigger(
    'CREATE TRIGGER segments_au AFTER UPDATE ON transcript_segments BEGIN INSERT INTO segment_search (segment_search, "rowid", body) VALUES (\'delete\', old.id, coalesce(old.cleaned_text, old.raw_text)); INSERT INTO segment_search ("rowid", body) VALUES (new.id, coalesce(new.cleaned_text, new.raw_text)); END',
    'segments_au',
  );
  late final Trigger notesAi = Trigger(
    'CREATE TRIGGER notes_ai AFTER INSERT ON notes BEGIN INSERT INTO note_search ("rowid", body) VALUES (new.id, new.title || \' \' || new.body); END',
    'notes_ai',
  );
  late final Trigger notesAd = Trigger(
    'CREATE TRIGGER notes_ad AFTER DELETE ON notes BEGIN INSERT INTO note_search (note_search, "rowid", body) VALUES (\'delete\', old.id, old.title || \' \' || old.body); END',
    'notes_ad',
  );
  late final Trigger notesAu = Trigger(
    'CREATE TRIGGER notes_au AFTER UPDATE ON notes BEGIN INSERT INTO note_search (note_search, "rowid", body) VALUES (\'delete\', old.id, old.title || \' \' || old.body); INSERT INTO note_search ("rowid", body) VALUES (new.id, new.title || \' \' || new.body); END',
    'notes_au',
  );
  late final Trigger wikiAi = Trigger(
    'CREATE TRIGGER wiki_ai AFTER INSERT ON wiki_entries BEGIN INSERT INTO wiki_search ("rowid", body) VALUES (new.id, new.canonical_name || \' \' || coalesce(new.summary, \'\') || \' \' || new.body); END',
    'wiki_ai',
  );
  late final Trigger wikiAd = Trigger(
    'CREATE TRIGGER wiki_ad AFTER DELETE ON wiki_entries BEGIN INSERT INTO wiki_search (wiki_search, "rowid", body) VALUES (\'delete\', old.id, old.canonical_name || \' \' || coalesce(old.summary, \'\') || \' \' || old.body); END',
    'wiki_ad',
  );
  late final Trigger wikiAu = Trigger(
    'CREATE TRIGGER wiki_au AFTER UPDATE ON wiki_entries BEGIN INSERT INTO wiki_search (wiki_search, "rowid", body) VALUES (\'delete\', old.id, old.canonical_name || \' \' || coalesce(old.summary, \'\') || \' \' || old.body); INSERT INTO wiki_search ("rowid", body) VALUES (new.id, new.canonical_name || \' \' || coalesce(new.summary, \'\') || \' \' || new.body); END',
    'wiki_au',
  );
  late final $WikiAliasesTable wikiAliases = $WikiAliasesTable(this);
  late final Trigger aliasesAi = Trigger(
    'CREATE TRIGGER aliases_ai AFTER INSERT ON wiki_aliases BEGIN INSERT INTO alias_search ("rowid", alias) VALUES (new.id, new.alias); END',
    'aliases_ai',
  );
  late final Trigger aliasesAd = Trigger(
    'CREATE TRIGGER aliases_ad AFTER DELETE ON wiki_aliases BEGIN INSERT INTO alias_search (alias_search, "rowid", alias) VALUES (\'delete\', old.id, old.alias); END',
    'aliases_ad',
  );
  late final Trigger aliasesAu = Trigger(
    'CREATE TRIGGER aliases_au AFTER UPDATE ON wiki_aliases BEGIN INSERT INTO alias_search (alias_search, "rowid", alias) VALUES (\'delete\', old.id, old.alias); INSERT INTO alias_search ("rowid", alias) VALUES (new.id, new.alias); END',
    'aliases_au',
  );
  late final Index wikiEntriesKindSlug = Index(
    'wiki_entries_kind_slug',
    'CREATE UNIQUE INDEX wiki_entries_kind_slug ON wiki_entries (kind, slug)',
  );
  late final Index wikiEntriesSpeaker = Index(
    'wiki_entries_speaker',
    'CREATE INDEX wiki_entries_speaker ON wiki_entries (speaker_id)',
  );
  late final Index wikiAliasesEntry = Index(
    'wiki_aliases_entry',
    'CREATE INDEX wiki_aliases_entry ON wiki_aliases (entry_id)',
  );
  late final $CorrectionsTable corrections = $CorrectionsTable(this);
  late final $ModelsTable models = $ModelsTable(this);
  late final $SettingsTable settings = $SettingsTable(this);
  late final $SpeakerSamplesTable speakerSamples = $SpeakerSamplesTable(this);
  late final $WikiLinksTable wikiLinks = $WikiLinksTable(this);
  late final $WikiSuggestionsTable wikiSuggestions = $WikiSuggestionsTable(
    this,
  );
  late final $AskThreadsTable askThreads = $AskThreadsTable(this);
  late final $AskTurnsTable askTurns = $AskTurnsTable(this);
  late final $PassageEmbeddingsTable passageEmbeddings =
      $PassageEmbeddingsTable(this);
  late final $DoneToDosTable doneToDos = $DoneToDosTable(this);
  late final Index speakerSamplesSpeaker = Index(
    'speaker_samples_speaker',
    'CREATE INDEX speaker_samples_speaker ON speaker_samples (speaker_id)',
  );
  late final Index speakerSamplesRecording = Index(
    'speaker_samples_recording',
    'CREATE INDEX speaker_samples_recording ON speaker_samples (recording_id)',
  );
  late final Index wikiLinksEntryTime = Index(
    'wiki_links_entry_time',
    'CREATE INDEX wiki_links_entry_time ON wiki_links (entry_id, occurred_at)',
  );
  late final Index wikiLinksRecording = Index(
    'wiki_links_recording',
    'CREATE INDEX wiki_links_recording ON wiki_links (recording_id)',
  );
  late final Index wikiSuggestionsStatus = Index(
    'wiki_suggestions_status',
    'CREATE INDEX wiki_suggestions_status ON wiki_suggestions (status)',
  );
  late final Index wikiSuggestionsPair = Index(
    'wiki_suggestions_pair',
    'CREATE UNIQUE INDEX wiki_suggestions_pair ON wiki_suggestions (kind, target_entry_id, normalized_candidate)',
  );
  late final Index askThreadsUpdatedAt = Index(
    'ask_threads_updated_at',
    'CREATE INDEX ask_threads_updated_at ON ask_threads (updated_at)',
  );
  late final Index askTurnsThreadPosition = Index(
    'ask_turns_thread_position',
    'CREATE UNIQUE INDEX ask_turns_thread_position ON ask_turns (thread_id, position)',
  );
  late final Index passageEmbeddingsRecording = Index(
    'passage_embeddings_recording',
    'CREATE INDEX passage_embeddings_recording ON passage_embeddings (recording_id)',
  );
  late final Index passageEmbeddingsModel = Index(
    'passage_embeddings_model',
    'CREATE INDEX passage_embeddings_model ON passage_embeddings (model_id, dim)',
  );
  Selectable<SearchSegmentsResult> searchSegments(
    String query,
    int limit, {
    SearchSegments$only? only,
  }) {
    var $arrayStartIndex = 3;
    final generatedonly = $write(
      only?.call(
            this.segmentSearch,
            alias(this.transcriptSegments, 's'),
            alias(this.recordings, 'r'),
          ) ??
          const CustomExpression('(TRUE)'),
      hasMultipleTables: true,
      startIndex: $arrayStartIndex,
    );
    $arrayStartIndex += generatedonly.amountOfVariables;
    return customSelect(
      'SELECT s.id, s.recording_id, s.idx, s.start_ms, s.speaker_id, r.title, r.started_at, snippet(segment_search, 0, \'«\', \'»\', \'…\', 24) AS snip, bm25(segment_search) AS score FROM segment_search JOIN transcript_segments AS s ON s.id = segment_search."rowid" JOIN recordings AS r ON r.id = s.recording_id WHERE segment_search MATCH ?1 AND r.deleted_at IS NULL AND ${generatedonly.sql} ORDER BY score LIMIT ?2',
      variables: [
        Variable<String>(query),
        Variable<int>(limit),
        ...generatedonly.introducedVariables,
      ],
      readsFrom: {
        this.transcriptSegments,
        this.recordings,
        this.segmentSearch,
        ...generatedonly.watchedTables,
      },
    ).map(
      (QueryRow row) => SearchSegmentsResult(
        id: row.read<int>('id'),
        recordingId: row.read<int>('recording_id'),
        idx: row.read<int>('idx'),
        startMs: row.read<int>('start_ms'),
        speakerId: row.readNullable<int>('speaker_id'),
        title: row.read<String>('title'),
        startedAt: row.read<int>('started_at'),
        snip: row.readNullable<String>('snip'),
        score: row.read<double>('score'),
      ),
    );
  }

  Selectable<SearchNotesResult> searchNotes(
    String query,
    int limit, {
    SearchNotes$only? only,
  }) {
    var $arrayStartIndex = 3;
    final generatedonly = $write(
      only?.call(
            this.noteSearch,
            alias(this.notes, 'n'),
            alias(this.recordings, 'r'),
          ) ??
          const CustomExpression('(TRUE)'),
      hasMultipleTables: true,
      startIndex: $arrayStartIndex,
    );
    $arrayStartIndex += generatedonly.amountOfVariables;
    return customSelect(
      'SELECT n.id, n.recording_id, n.title, n.kind, n.generated_by, snippet(note_search, 0, \'«\', \'»\', \'…\', 24) AS snip, bm25(note_search) AS score FROM note_search JOIN notes AS n ON n.id = note_search."rowid" LEFT JOIN recordings AS r ON r.id = n.recording_id WHERE note_search MATCH ?1 AND (n.recording_id IS NULL OR r.deleted_at IS NULL) AND ${generatedonly.sql} ORDER BY score LIMIT ?2',
      variables: [
        Variable<String>(query),
        Variable<int>(limit),
        ...generatedonly.introducedVariables,
      ],
      readsFrom: {
        this.notes,
        this.noteSearch,
        this.recordings,
        ...generatedonly.watchedTables,
      },
    ).map(
      (QueryRow row) => SearchNotesResult(
        id: row.read<int>('id'),
        recordingId: row.readNullable<int>('recording_id'),
        title: row.read<String>('title'),
        kind: $NotesTable.$converterkind.fromSql(row.read<String>('kind')),
        generatedBy: row.readNullable<String>('generated_by'),
        snip: row.readNullable<String>('snip'),
        score: row.read<double>('score'),
      ),
    );
  }

  Selectable<FindSegmentsResult> findSegments(String query, int perRecording) {
    return customSelect(
      'WITH hits AS (SELECT s.id, s.recording_id, s.start_ms, bm25(segment_search) AS score FROM segment_search JOIN transcript_segments AS s ON s.id = segment_search."rowid" JOIN recordings AS r ON r.id = s.recording_id WHERE segment_search MATCH ?1 AND r.deleted_at IS NULL), ranked AS (SELECT id, recording_id, start_ms, score, row_number() OVER (PARTITION BY recording_id ORDER BY score, start_ms) AS place, count(*) OVER (PARTITION BY recording_id) AS matches FROM hits) SELECT id, recording_id, start_ms, score, matches FROM ranked WHERE place <= ?2 ORDER BY recording_id, place',
      variables: [Variable<String>(query), Variable<int>(perRecording)],
      readsFrom: {this.transcriptSegments, this.segmentSearch, this.recordings},
    ).map(
      (QueryRow row) => FindSegmentsResult(
        id: row.read<int>('id'),
        recordingId: row.read<int>('recording_id'),
        startMs: row.read<int>('start_ms'),
        score: row.read<double>('score'),
        matches: row.read<int>('matches'),
      ),
    );
  }

  Selectable<HighlightSegmentsResult> highlightSegments(
    String query,
    List<int> ids,
  ) {
    var $arrayStartIndex = 2;
    final expandedids = $expandVar($arrayStartIndex, ids.length);
    $arrayStartIndex += ids.length;
    return customSelect(
      'SELECT segment_search."rowid" AS id, highlight(segment_search, 0, char(2), char(3)) AS marked FROM segment_search WHERE segment_search MATCH ?1 AND +segment_search."rowid" IN ($expandedids)',
      variables: [Variable<String>(query), for (var $ in ids) Variable<int>($)],
      readsFrom: {this.segmentSearch},
    ).map(
      (QueryRow row) => HighlightSegmentsResult(
        id: row.read<int>('id'),
        marked: row.readNullable<String>('marked'),
      ),
    );
  }

  Selectable<FindRecordingNotesResult> findRecordingNotes(String query) {
    return customSelect(
      'SELECT n.id, n.recording_id AS recording_id, n.title, n.kind, highlight(note_search, 0, char(2), char(3)) AS marked, bm25(note_search) AS score FROM note_search JOIN notes AS n ON n.id = note_search."rowid" JOIN recordings AS r ON r.id = n.recording_id WHERE note_search MATCH ?1 AND n.kind <> \'cleanup\' AND r.deleted_at IS NULL ORDER BY score',
      variables: [Variable<String>(query)],
      readsFrom: {this.notes, this.noteSearch, this.recordings},
    ).map(
      (QueryRow row) => FindRecordingNotesResult(
        id: row.read<int>('id'),
        recordingId: row.readNullable<int>('recording_id'),
        title: row.read<String>('title'),
        kind: $NotesTable.$converterkind.fromSql(row.read<String>('kind')),
        marked: row.readNullable<String>('marked'),
        score: row.read<double>('score'),
      ),
    );
  }

  Selectable<SearchWikiResult> searchWiki(String query, int limit) {
    return customSelect(
      'SELECT w.id, w.kind, w.canonical_name, w.slug, w.summary, snippet(wiki_search, 0, \'«\', \'»\', \'…\', 24) AS snip, bm25(wiki_search) AS score FROM wiki_search JOIN wiki_entries AS w ON w.id = wiki_search."rowid" WHERE wiki_search MATCH ?1 ORDER BY score LIMIT ?2',
      variables: [Variable<String>(query), Variable<int>(limit)],
      readsFrom: {this.wikiEntries, this.wikiSearch},
    ).map(
      (QueryRow row) => SearchWikiResult(
        id: row.read<int>('id'),
        kind: $WikiEntriesTable.$converterkind.fromSql(
          row.read<String>('kind'),
        ),
        canonicalName: row.read<String>('canonical_name'),
        slug: row.read<String>('slug'),
        summary: row.readNullable<String>('summary'),
        snip: row.readNullable<String>('snip'),
        score: row.read<double>('score'),
      ),
    );
  }

  Selectable<SearchWikiAliasesResult> searchWikiAliases(
    String query,
    int limit,
  ) {
    return customSelect(
      'SELECT w.id, w.kind, w.canonical_name, w.slug, w.summary, a.alias, bm25(alias_search) AS score FROM alias_search JOIN wiki_aliases AS a ON a.id = alias_search."rowid" JOIN wiki_entries AS w ON w.id = a.entry_id WHERE alias_search MATCH ?1 ORDER BY score LIMIT ?2',
      variables: [Variable<String>(query), Variable<int>(limit)],
      readsFrom: {this.wikiEntries, this.wikiAliases, this.aliasSearch},
    ).map(
      (QueryRow row) => SearchWikiAliasesResult(
        id: row.read<int>('id'),
        kind: $WikiEntriesTable.$converterkind.fromSql(
          row.read<String>('kind'),
        ),
        canonicalName: row.read<String>('canonical_name'),
        slug: row.read<String>('slug'),
        summary: row.readNullable<String>('summary'),
        alias: row.read<String>('alias'),
        score: row.read<double>('score'),
      ),
    );
  }

  Selectable<int> countNewMentions(String query, int since) {
    return customSelect(
      'SELECT count(DISTINCT s.recording_id) AS c FROM segment_search JOIN transcript_segments AS s ON s.id = segment_search."rowid" JOIN recordings AS r ON r.id = s.recording_id WHERE segment_search MATCH ?1 AND r.deleted_at IS NULL AND r.id > ?2',
      variables: [Variable<String>(query), Variable<int>(since)],
      readsFrom: {this.transcriptSegments, this.segmentSearch, this.recordings},
    ).map((QueryRow row) => row.read<int>('c'));
  }

  Selectable<GrepCandidatesResult> grepCandidates(String query, int limit) {
    return customSelect(
      'SELECT s.id, s.recording_id, s.idx, s.start_ms, s.raw_text, s.cleaned_text, r.title, r.started_at FROM segment_search JOIN transcript_segments AS s ON s.id = segment_search."rowid" JOIN recordings AS r ON r.id = s.recording_id WHERE segment_search MATCH ?1 AND r.deleted_at IS NULL ORDER BY s.recording_id, s.idx LIMIT ?2',
      variables: [Variable<String>(query), Variable<int>(limit)],
      readsFrom: {this.transcriptSegments, this.recordings, this.segmentSearch},
    ).map(
      (QueryRow row) => GrepCandidatesResult(
        id: row.read<int>('id'),
        recordingId: row.read<int>('recording_id'),
        idx: row.read<int>('idx'),
        startMs: row.read<int>('start_ms'),
        rawText: row.read<String>('raw_text'),
        cleanedText: row.readNullable<String>('cleaned_text'),
        title: row.read<String>('title'),
        startedAt: row.read<int>('started_at'),
      ),
    );
  }

  Selectable<GrepScanAllResult> grepScanAll(int limit) {
    return customSelect(
      'SELECT s.id, s.recording_id, s.idx, s.start_ms, s.raw_text, s.cleaned_text, r.title, r.started_at FROM transcript_segments AS s JOIN recordings AS r ON r.id = s.recording_id WHERE r.deleted_at IS NULL ORDER BY s.recording_id, s.idx LIMIT ?1',
      variables: [Variable<int>(limit)],
      readsFrom: {this.transcriptSegments, this.recordings},
    ).map(
      (QueryRow row) => GrepScanAllResult(
        id: row.read<int>('id'),
        recordingId: row.read<int>('recording_id'),
        idx: row.read<int>('idx'),
        startMs: row.read<int>('start_ms'),
        rawText: row.read<String>('raw_text'),
        cleanedText: row.readNullable<String>('cleaned_text'),
        title: row.read<String>('title'),
        startedAt: row.read<int>('started_at'),
      ),
    );
  }

  Selectable<GrepContextResult> grepContext(
    int recordingId,
    int fromIdx,
    int toIdx,
  ) {
    return customSelect(
      'SELECT s.id, s.idx, s.start_ms, s.raw_text, s.cleaned_text FROM transcript_segments AS s WHERE s.recording_id = ?1 AND s.idx BETWEEN ?2 AND ?3 ORDER BY s.idx',
      variables: [
        Variable<int>(recordingId),
        Variable<int>(fromIdx),
        Variable<int>(toIdx),
      ],
      readsFrom: {this.transcriptSegments},
    ).map(
      (QueryRow row) => GrepContextResult(
        id: row.read<int>('id'),
        idx: row.read<int>('idx'),
        startMs: row.read<int>('start_ms'),
        rawText: row.read<String>('raw_text'),
        cleanedText: row.readNullable<String>('cleaned_text'),
      ),
    );
  }

  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    recordings,
    speakers,
    transcriptSegments,
    embedSegmentsAi,
    embedSegmentsAd,
    embedSegmentsAu,
    notes,
    embedNotesAi,
    embedNotesAd,
    embedNotesAu,
    embedRecordingsTitle,
    segmentsRecordingIdx,
    segmentsRecordingStart,
    segmentsSpeaker,
    recordingsStartedAt,
    notesRecordingKind,
    segmentContent,
    segmentSearch,
    noteContent,
    noteSearch,
    wikiEntries,
    wikiContent,
    wikiSearch,
    aliasSearch,
    segmentsAi,
    segmentsAd,
    segmentsAu,
    notesAi,
    notesAd,
    notesAu,
    wikiAi,
    wikiAd,
    wikiAu,
    wikiAliases,
    aliasesAi,
    aliasesAd,
    aliasesAu,
    wikiEntriesKindSlug,
    wikiEntriesSpeaker,
    wikiAliasesEntry,
    corrections,
    models,
    settings,
    speakerSamples,
    wikiLinks,
    wikiSuggestions,
    askThreads,
    askTurns,
    passageEmbeddings,
    doneToDos,
    speakerSamplesSpeaker,
    speakerSamplesRecording,
    wikiLinksEntryTime,
    wikiLinksRecording,
    wikiSuggestionsStatus,
    wikiSuggestionsPair,
    askThreadsUpdatedAt,
    askTurnsThreadPosition,
    passageEmbeddingsRecording,
    passageEmbeddingsModel,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('transcript_segments', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'speakers',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('transcript_segments', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'transcript_segments',
        limitUpdateKind: UpdateKind.insert,
      ),
      result: [TableUpdate('recordings', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'transcript_segments',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('recordings', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'transcript_segments',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('recordings', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('notes', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.insert,
      ),
      result: [TableUpdate('recordings', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('recordings', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('recordings', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('recordings', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'speakers',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_entries', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'transcript_segments',
        limitUpdateKind: UpdateKind.insert,
      ),
      result: [TableUpdate('segment_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'transcript_segments',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('segment_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'transcript_segments',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('segment_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.insert,
      ),
      result: [TableUpdate('note_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('note_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('note_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_entries',
        limitUpdateKind: UpdateKind.insert,
      ),
      result: [TableUpdate('wiki_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_entries',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('wiki_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_aliases', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_aliases',
        limitUpdateKind: UpdateKind.insert,
      ),
      result: [TableUpdate('alias_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_aliases',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('alias_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_aliases',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('alias_search', kind: UpdateKind.insert)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'speakers',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('speaker_samples', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('speaker_samples', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_links', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_links', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'transcript_segments',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_links', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_links', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_suggestions', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'wiki_entries',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_suggestions', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'speakers',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_suggestions', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('wiki_suggestions', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'ask_threads',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('ask_turns', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('passage_embeddings', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'notes',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('passage_embeddings', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'recordings',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('done_to_dos', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$RecordingsTableCreateCompanionBuilder =
    RecordingsCompanion Function({
      Value<int> id,
      required String uuid,
      required String title,
      Value<bool> titleIsAuto,
      required int startedAt,
      Value<int?> endedAt,
      Value<int> durationMs,
      required RecordingKind kind,
      Value<String?> audioPath,
      Value<int?> audioBytes,
      Value<bool> audioRetained,
      required String asrModelId,
      Value<String?> asrLanguage,
      Value<String?> llmModelId,
      required int effectiveSampleRate,
      required RecordingLifecycle state,
      Value<String?> errorMessage,
      Value<int?> indexedAt,
      Value<int?> summaryPendingSince,
      Value<int> summaryAttempts,
      Value<SummaryShape?> summaryShape,
      Value<String?> importedFrom,
      Value<int?> embeddedAt,
      Value<int?> deletedAt,
    });
typedef $$RecordingsTableUpdateCompanionBuilder =
    RecordingsCompanion Function({
      Value<int> id,
      Value<String> uuid,
      Value<String> title,
      Value<bool> titleIsAuto,
      Value<int> startedAt,
      Value<int?> endedAt,
      Value<int> durationMs,
      Value<RecordingKind> kind,
      Value<String?> audioPath,
      Value<int?> audioBytes,
      Value<bool> audioRetained,
      Value<String> asrModelId,
      Value<String?> asrLanguage,
      Value<String?> llmModelId,
      Value<int> effectiveSampleRate,
      Value<RecordingLifecycle> state,
      Value<String?> errorMessage,
      Value<int?> indexedAt,
      Value<int?> summaryPendingSince,
      Value<int> summaryAttempts,
      Value<SummaryShape?> summaryShape,
      Value<String?> importedFrom,
      Value<int?> embeddedAt,
      Value<int?> deletedAt,
    });

final class $$RecordingsTableReferences
    extends BaseReferences<_$AppDatabase, $RecordingsTable, RecordingRow> {
  $$RecordingsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<
    $TranscriptSegmentsTable,
    List<TranscriptSegmentRow>
  >
  _transcriptSegmentsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.transcriptSegments,
        aliasName: 'recordings__id__transcript_segments__recording_id',
      );

  $$TranscriptSegmentsTableProcessedTableManager get transcriptSegmentsRefs {
    final manager = $$TranscriptSegmentsTableTableManager(
      $_db,
      $_db.transcriptSegments,
    ).filter((f) => f.recordingId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _transcriptSegmentsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$NotesTable, List<NoteRow>> _notesRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.notes,
    aliasName: 'recordings__id__notes__recording_id',
  );

  $$NotesTableProcessedTableManager get notesRefs {
    final manager = $$NotesTableTableManager(
      $_db,
      $_db.notes,
    ).filter((f) => f.recordingId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_notesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$SpeakerSamplesTable, List<SpeakerSampleRow>>
  _speakerSamplesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.speakerSamples,
    aliasName: 'recordings__id__speaker_samples__recording_id',
  );

  $$SpeakerSamplesTableProcessedTableManager get speakerSamplesRefs {
    final manager = $$SpeakerSamplesTableTableManager(
      $_db,
      $_db.speakerSamples,
    ).filter((f) => f.recordingId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_speakerSamplesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$WikiLinksTable, List<WikiLinkRow>>
  _wikiLinksRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiLinks,
    aliasName: 'recordings__id__wiki_links__recording_id',
  );

  $$WikiLinksTableProcessedTableManager get wikiLinksRefs {
    final manager = $$WikiLinksTableTableManager(
      $_db,
      $_db.wikiLinks,
    ).filter((f) => f.recordingId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_wikiLinksRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$WikiSuggestionsTable, List<WikiSuggestionRow>>
  _wikiSuggestionsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiSuggestions,
    aliasName: 'recordings__id__wiki_suggestions__evidence_recording_id',
  );

  $$WikiSuggestionsTableProcessedTableManager get wikiSuggestionsRefs {
    final manager =
        $$WikiSuggestionsTableTableManager($_db, $_db.wikiSuggestions).filter(
          (f) => f.evidenceRecordingId.id.sqlEquals($_itemColumn<int>('id')!),
        );

    final cache = $_typedResult.readTableOrNull(
      _wikiSuggestionsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PassageEmbeddingsTable, List<PassageEmbeddingRow>>
  _passageEmbeddingsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.passageEmbeddings,
        aliasName: 'recordings__id__passage_embeddings__recording_id',
      );

  $$PassageEmbeddingsTableProcessedTableManager get passageEmbeddingsRefs {
    final manager = $$PassageEmbeddingsTableTableManager(
      $_db,
      $_db.passageEmbeddings,
    ).filter((f) => f.recordingId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _passageEmbeddingsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$DoneToDosTable, List<DoneToDoRow>>
  _doneToDosRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.doneToDos,
    aliasName: 'recordings__id__done_to_dos__recording_id',
  );

  $$DoneToDosTableProcessedTableManager get doneToDosRefs {
    final manager = $$DoneToDosTableTableManager(
      $_db,
      $_db.doneToDos,
    ).filter((f) => f.recordingId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_doneToDosRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$RecordingsTableFilterComposer
    extends Composer<_$AppDatabase, $RecordingsTable> {
  $$RecordingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get titleIsAuto => $composableBuilder(
    column: $table.titleIsAuto,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<RecordingKind, RecordingKind, String>
  get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get audioPath => $composableBuilder(
    column: $table.audioPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get audioBytes => $composableBuilder(
    column: $table.audioBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get audioRetained => $composableBuilder(
    column: $table.audioRetained,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get asrModelId => $composableBuilder(
    column: $table.asrModelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get asrLanguage => $composableBuilder(
    column: $table.asrLanguage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get llmModelId => $composableBuilder(
    column: $table.llmModelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get effectiveSampleRate => $composableBuilder(
    column: $table.effectiveSampleRate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<RecordingLifecycle, RecordingLifecycle, String>
  get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get indexedAt => $composableBuilder(
    column: $table.indexedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get summaryPendingSince => $composableBuilder(
    column: $table.summaryPendingSince,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get summaryAttempts => $composableBuilder(
    column: $table.summaryAttempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<SummaryShape?, SummaryShape, String>
  get summaryShape => $composableBuilder(
    column: $table.summaryShape,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get importedFrom => $composableBuilder(
    column: $table.importedFrom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get embeddedAt => $composableBuilder(
    column: $table.embeddedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> transcriptSegmentsRefs(
    Expression<bool> Function($$TranscriptSegmentsTableFilterComposer f) f,
  ) {
    final $$TranscriptSegmentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.transcriptSegments,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TranscriptSegmentsTableFilterComposer(
            $db: $db,
            $table: $db.transcriptSegments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> notesRefs(
    Expression<bool> Function($$NotesTableFilterComposer f) f,
  ) {
    final $$NotesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableFilterComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> speakerSamplesRefs(
    Expression<bool> Function($$SpeakerSamplesTableFilterComposer f) f,
  ) {
    final $$SpeakerSamplesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.speakerSamples,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakerSamplesTableFilterComposer(
            $db: $db,
            $table: $db.speakerSamples,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> wikiLinksRefs(
    Expression<bool> Function($$WikiLinksTableFilterComposer f) f,
  ) {
    final $$WikiLinksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableFilterComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> wikiSuggestionsRefs(
    Expression<bool> Function($$WikiSuggestionsTableFilterComposer f) f,
  ) {
    final $$WikiSuggestionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.evidenceRecordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableFilterComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> passageEmbeddingsRefs(
    Expression<bool> Function($$PassageEmbeddingsTableFilterComposer f) f,
  ) {
    final $$PassageEmbeddingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.passageEmbeddings,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PassageEmbeddingsTableFilterComposer(
            $db: $db,
            $table: $db.passageEmbeddings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> doneToDosRefs(
    Expression<bool> Function($$DoneToDosTableFilterComposer f) f,
  ) {
    final $$DoneToDosTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.doneToDos,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DoneToDosTableFilterComposer(
            $db: $db,
            $table: $db.doneToDos,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$RecordingsTableOrderingComposer
    extends Composer<_$AppDatabase, $RecordingsTable> {
  $$RecordingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get titleIsAuto => $composableBuilder(
    column: $table.titleIsAuto,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endedAt => $composableBuilder(
    column: $table.endedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get audioPath => $composableBuilder(
    column: $table.audioPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get audioBytes => $composableBuilder(
    column: $table.audioBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get audioRetained => $composableBuilder(
    column: $table.audioRetained,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get asrModelId => $composableBuilder(
    column: $table.asrModelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get asrLanguage => $composableBuilder(
    column: $table.asrLanguage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get llmModelId => $composableBuilder(
    column: $table.llmModelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get effectiveSampleRate => $composableBuilder(
    column: $table.effectiveSampleRate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get indexedAt => $composableBuilder(
    column: $table.indexedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get summaryPendingSince => $composableBuilder(
    column: $table.summaryPendingSince,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get summaryAttempts => $composableBuilder(
    column: $table.summaryAttempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get summaryShape => $composableBuilder(
    column: $table.summaryShape,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get importedFrom => $composableBuilder(
    column: $table.importedFrom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get embeddedAt => $composableBuilder(
    column: $table.embeddedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecordingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $RecordingsTable> {
  $$RecordingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get uuid =>
      $composableBuilder(column: $table.uuid, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<bool> get titleIsAuto => $composableBuilder(
    column: $table.titleIsAuto,
    builder: (column) => column,
  );

  GeneratedColumn<int> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<int> get endedAt =>
      $composableBuilder(column: $table.endedAt, builder: (column) => column);

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<RecordingKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get audioPath =>
      $composableBuilder(column: $table.audioPath, builder: (column) => column);

  GeneratedColumn<int> get audioBytes => $composableBuilder(
    column: $table.audioBytes,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get audioRetained => $composableBuilder(
    column: $table.audioRetained,
    builder: (column) => column,
  );

  GeneratedColumn<String> get asrModelId => $composableBuilder(
    column: $table.asrModelId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get asrLanguage => $composableBuilder(
    column: $table.asrLanguage,
    builder: (column) => column,
  );

  GeneratedColumn<String> get llmModelId => $composableBuilder(
    column: $table.llmModelId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get effectiveSampleRate => $composableBuilder(
    column: $table.effectiveSampleRate,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<RecordingLifecycle, String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get indexedAt =>
      $composableBuilder(column: $table.indexedAt, builder: (column) => column);

  GeneratedColumn<int> get summaryPendingSince => $composableBuilder(
    column: $table.summaryPendingSince,
    builder: (column) => column,
  );

  GeneratedColumn<int> get summaryAttempts => $composableBuilder(
    column: $table.summaryAttempts,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<SummaryShape?, String> get summaryShape =>
      $composableBuilder(
        column: $table.summaryShape,
        builder: (column) => column,
      );

  GeneratedColumn<String> get importedFrom => $composableBuilder(
    column: $table.importedFrom,
    builder: (column) => column,
  );

  GeneratedColumn<int> get embeddedAt => $composableBuilder(
    column: $table.embeddedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  Expression<T> transcriptSegmentsRefs<T extends Object>(
    Expression<T> Function($$TranscriptSegmentsTableAnnotationComposer a) f,
  ) {
    final $$TranscriptSegmentsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.transcriptSegments,
          getReferencedColumn: (t) => t.recordingId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$TranscriptSegmentsTableAnnotationComposer(
                $db: $db,
                $table: $db.transcriptSegments,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> notesRefs<T extends Object>(
    Expression<T> Function($$NotesTableAnnotationComposer a) f,
  ) {
    final $$NotesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableAnnotationComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> speakerSamplesRefs<T extends Object>(
    Expression<T> Function($$SpeakerSamplesTableAnnotationComposer a) f,
  ) {
    final $$SpeakerSamplesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.speakerSamples,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakerSamplesTableAnnotationComposer(
            $db: $db,
            $table: $db.speakerSamples,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> wikiLinksRefs<T extends Object>(
    Expression<T> Function($$WikiLinksTableAnnotationComposer a) f,
  ) {
    final $$WikiLinksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> wikiSuggestionsRefs<T extends Object>(
    Expression<T> Function($$WikiSuggestionsTableAnnotationComposer a) f,
  ) {
    final $$WikiSuggestionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.evidenceRecordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> passageEmbeddingsRefs<T extends Object>(
    Expression<T> Function($$PassageEmbeddingsTableAnnotationComposer a) f,
  ) {
    final $$PassageEmbeddingsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.passageEmbeddings,
          getReferencedColumn: (t) => t.recordingId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$PassageEmbeddingsTableAnnotationComposer(
                $db: $db,
                $table: $db.passageEmbeddings,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> doneToDosRefs<T extends Object>(
    Expression<T> Function($$DoneToDosTableAnnotationComposer a) f,
  ) {
    final $$DoneToDosTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.doneToDos,
      getReferencedColumn: (t) => t.recordingId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DoneToDosTableAnnotationComposer(
            $db: $db,
            $table: $db.doneToDos,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$RecordingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $RecordingsTable,
          RecordingRow,
          $$RecordingsTableFilterComposer,
          $$RecordingsTableOrderingComposer,
          $$RecordingsTableAnnotationComposer,
          $$RecordingsTableCreateCompanionBuilder,
          $$RecordingsTableUpdateCompanionBuilder,
          (RecordingRow, $$RecordingsTableReferences),
          RecordingRow,
          PrefetchHooks Function({
            bool transcriptSegmentsRefs,
            bool notesRefs,
            bool speakerSamplesRefs,
            bool wikiLinksRefs,
            bool wikiSuggestionsRefs,
            bool passageEmbeddingsRefs,
            bool doneToDosRefs,
          })
        > {
  $$RecordingsTableTableManager(_$AppDatabase db, $RecordingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecordingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RecordingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RecordingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> uuid = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<bool> titleIsAuto = const Value.absent(),
                Value<int> startedAt = const Value.absent(),
                Value<int?> endedAt = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<RecordingKind> kind = const Value.absent(),
                Value<String?> audioPath = const Value.absent(),
                Value<int?> audioBytes = const Value.absent(),
                Value<bool> audioRetained = const Value.absent(),
                Value<String> asrModelId = const Value.absent(),
                Value<String?> asrLanguage = const Value.absent(),
                Value<String?> llmModelId = const Value.absent(),
                Value<int> effectiveSampleRate = const Value.absent(),
                Value<RecordingLifecycle> state = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int?> indexedAt = const Value.absent(),
                Value<int?> summaryPendingSince = const Value.absent(),
                Value<int> summaryAttempts = const Value.absent(),
                Value<SummaryShape?> summaryShape = const Value.absent(),
                Value<String?> importedFrom = const Value.absent(),
                Value<int?> embeddedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
              }) => RecordingsCompanion(
                id: id,
                uuid: uuid,
                title: title,
                titleIsAuto: titleIsAuto,
                startedAt: startedAt,
                endedAt: endedAt,
                durationMs: durationMs,
                kind: kind,
                audioPath: audioPath,
                audioBytes: audioBytes,
                audioRetained: audioRetained,
                asrModelId: asrModelId,
                asrLanguage: asrLanguage,
                llmModelId: llmModelId,
                effectiveSampleRate: effectiveSampleRate,
                state: state,
                errorMessage: errorMessage,
                indexedAt: indexedAt,
                summaryPendingSince: summaryPendingSince,
                summaryAttempts: summaryAttempts,
                summaryShape: summaryShape,
                importedFrom: importedFrom,
                embeddedAt: embeddedAt,
                deletedAt: deletedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String uuid,
                required String title,
                Value<bool> titleIsAuto = const Value.absent(),
                required int startedAt,
                Value<int?> endedAt = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                required RecordingKind kind,
                Value<String?> audioPath = const Value.absent(),
                Value<int?> audioBytes = const Value.absent(),
                Value<bool> audioRetained = const Value.absent(),
                required String asrModelId,
                Value<String?> asrLanguage = const Value.absent(),
                Value<String?> llmModelId = const Value.absent(),
                required int effectiveSampleRate,
                required RecordingLifecycle state,
                Value<String?> errorMessage = const Value.absent(),
                Value<int?> indexedAt = const Value.absent(),
                Value<int?> summaryPendingSince = const Value.absent(),
                Value<int> summaryAttempts = const Value.absent(),
                Value<SummaryShape?> summaryShape = const Value.absent(),
                Value<String?> importedFrom = const Value.absent(),
                Value<int?> embeddedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
              }) => RecordingsCompanion.insert(
                id: id,
                uuid: uuid,
                title: title,
                titleIsAuto: titleIsAuto,
                startedAt: startedAt,
                endedAt: endedAt,
                durationMs: durationMs,
                kind: kind,
                audioPath: audioPath,
                audioBytes: audioBytes,
                audioRetained: audioRetained,
                asrModelId: asrModelId,
                asrLanguage: asrLanguage,
                llmModelId: llmModelId,
                effectiveSampleRate: effectiveSampleRate,
                state: state,
                errorMessage: errorMessage,
                indexedAt: indexedAt,
                summaryPendingSince: summaryPendingSince,
                summaryAttempts: summaryAttempts,
                summaryShape: summaryShape,
                importedFrom: importedFrom,
                embeddedAt: embeddedAt,
                deletedAt: deletedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RecordingsTable, RecordingRow>(table),
                  $$RecordingsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                transcriptSegmentsRefs = false,
                notesRefs = false,
                speakerSamplesRefs = false,
                wikiLinksRefs = false,
                wikiSuggestionsRefs = false,
                passageEmbeddingsRefs = false,
                doneToDosRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (transcriptSegmentsRefs) db.transcriptSegments,
                    if (notesRefs) db.notes,
                    if (speakerSamplesRefs) db.speakerSamples,
                    if (wikiLinksRefs) db.wikiLinks,
                    if (wikiSuggestionsRefs) db.wikiSuggestions,
                    if (passageEmbeddingsRefs) db.passageEmbeddings,
                    if (doneToDosRefs) db.doneToDos,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (transcriptSegmentsRefs)
                        await $_getPrefetchedDataByColumns<
                          RecordingRow,
                          $RecordingsTable,
                          TranscriptSegmentRow,
                          $TranscriptSegmentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$RecordingsTableReferences
                              ._transcriptSegmentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$RecordingsTableReferences(
                                db,
                                table,
                                p0,
                              ).transcriptSegmentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'recording_id',
                          typedResults: items,
                        ),
                      if (notesRefs)
                        await $_getPrefetchedDataByColumns<
                          RecordingRow,
                          $RecordingsTable,
                          NoteRow,
                          $NotesTable
                        >(
                          currentTable: table,
                          referencedTable: $$RecordingsTableReferences
                              ._notesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$RecordingsTableReferences(
                                db,
                                table,
                                p0,
                              ).notesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'recording_id',
                          typedResults: items,
                        ),
                      if (speakerSamplesRefs)
                        await $_getPrefetchedDataByColumns<
                          RecordingRow,
                          $RecordingsTable,
                          SpeakerSampleRow,
                          $SpeakerSamplesTable
                        >(
                          currentTable: table,
                          referencedTable: $$RecordingsTableReferences
                              ._speakerSamplesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$RecordingsTableReferences(
                                db,
                                table,
                                p0,
                              ).speakerSamplesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'recording_id',
                          typedResults: items,
                        ),
                      if (wikiLinksRefs)
                        await $_getPrefetchedDataByColumns<
                          RecordingRow,
                          $RecordingsTable,
                          WikiLinkRow,
                          $WikiLinksTable
                        >(
                          currentTable: table,
                          referencedTable: $$RecordingsTableReferences
                              ._wikiLinksRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$RecordingsTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiLinksRefs,
                          currentColumn: 'id',
                          referencedColumn: 'recording_id',
                          typedResults: items,
                        ),
                      if (wikiSuggestionsRefs)
                        await $_getPrefetchedDataByColumns<
                          RecordingRow,
                          $RecordingsTable,
                          WikiSuggestionRow,
                          $WikiSuggestionsTable
                        >(
                          currentTable: table,
                          referencedTable: $$RecordingsTableReferences
                              ._wikiSuggestionsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$RecordingsTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiSuggestionsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'evidence_recording_id',
                          typedResults: items,
                        ),
                      if (passageEmbeddingsRefs)
                        await $_getPrefetchedDataByColumns<
                          RecordingRow,
                          $RecordingsTable,
                          PassageEmbeddingRow,
                          $PassageEmbeddingsTable
                        >(
                          currentTable: table,
                          referencedTable: $$RecordingsTableReferences
                              ._passageEmbeddingsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$RecordingsTableReferences(
                                db,
                                table,
                                p0,
                              ).passageEmbeddingsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'recording_id',
                          typedResults: items,
                        ),
                      if (doneToDosRefs)
                        await $_getPrefetchedDataByColumns<
                          RecordingRow,
                          $RecordingsTable,
                          DoneToDoRow,
                          $DoneToDosTable
                        >(
                          currentTable: table,
                          referencedTable: $$RecordingsTableReferences
                              ._doneToDosRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$RecordingsTableReferences(
                                db,
                                table,
                                p0,
                              ).doneToDosRefs,
                          currentColumn: 'id',
                          referencedColumn: 'recording_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$RecordingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $RecordingsTable,
      RecordingRow,
      $$RecordingsTableFilterComposer,
      $$RecordingsTableOrderingComposer,
      $$RecordingsTableAnnotationComposer,
      $$RecordingsTableCreateCompanionBuilder,
      $$RecordingsTableUpdateCompanionBuilder,
      (RecordingRow, $$RecordingsTableReferences),
      RecordingRow,
      PrefetchHooks Function({
        bool transcriptSegmentsRefs,
        bool notesRefs,
        bool speakerSamplesRefs,
        bool wikiLinksRefs,
        bool wikiSuggestionsRefs,
        bool passageEmbeddingsRefs,
        bool doneToDosRefs,
      })
    >;
typedef $$SpeakersTableCreateCompanionBuilder =
    SpeakersCompanion Function({
      Value<int> id,
      required String uuid,
      Value<String?> displayName,
      Value<bool> isSelf,
      Value<int> updateCount,
      required Uint8List embedding,
      required int embeddingDim,
      required String embeddingModelId,
      required int createdAt,
      required int lastSeenAt,
    });
typedef $$SpeakersTableUpdateCompanionBuilder =
    SpeakersCompanion Function({
      Value<int> id,
      Value<String> uuid,
      Value<String?> displayName,
      Value<bool> isSelf,
      Value<int> updateCount,
      Value<Uint8List> embedding,
      Value<int> embeddingDim,
      Value<String> embeddingModelId,
      Value<int> createdAt,
      Value<int> lastSeenAt,
    });

final class $$SpeakersTableReferences
    extends BaseReferences<_$AppDatabase, $SpeakersTable, SpeakerRow> {
  $$SpeakersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<
    $TranscriptSegmentsTable,
    List<TranscriptSegmentRow>
  >
  _transcriptSegmentsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.transcriptSegments,
        aliasName: 'speakers__id__transcript_segments__speaker_id',
      );

  $$TranscriptSegmentsTableProcessedTableManager get transcriptSegmentsRefs {
    final manager = $$TranscriptSegmentsTableTableManager(
      $_db,
      $_db.transcriptSegments,
    ).filter((f) => f.speakerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _transcriptSegmentsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$WikiEntriesTable, List<WikiEntryRow>>
  _wikiEntriesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiEntries,
    aliasName: 'speakers__id__wiki_entries__speaker_id',
  );

  $$WikiEntriesTableProcessedTableManager get wikiEntriesRefs {
    final manager = $$WikiEntriesTableTableManager(
      $_db,
      $_db.wikiEntries,
    ).filter((f) => f.speakerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_wikiEntriesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$SpeakerSamplesTable, List<SpeakerSampleRow>>
  _speakerSamplesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.speakerSamples,
    aliasName: 'speakers__id__speaker_samples__speaker_id',
  );

  $$SpeakerSamplesTableProcessedTableManager get speakerSamplesRefs {
    final manager = $$SpeakerSamplesTableTableManager(
      $_db,
      $_db.speakerSamples,
    ).filter((f) => f.speakerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_speakerSamplesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$WikiSuggestionsTable, List<WikiSuggestionRow>>
  _wikiSuggestionsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiSuggestions,
    aliasName: 'speakers__id__wiki_suggestions__speaker_id',
  );

  $$WikiSuggestionsTableProcessedTableManager get wikiSuggestionsRefs {
    final manager = $$WikiSuggestionsTableTableManager(
      $_db,
      $_db.wikiSuggestions,
    ).filter((f) => f.speakerId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _wikiSuggestionsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$SpeakersTableFilterComposer
    extends Composer<_$AppDatabase, $SpeakersTable> {
  $$SpeakersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isSelf => $composableBuilder(
    column: $table.isSelf,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updateCount => $composableBuilder(
    column: $table.updateCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get embedding => $composableBuilder(
    column: $table.embedding,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get embeddingDim => $composableBuilder(
    column: $table.embeddingDim,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get embeddingModelId => $composableBuilder(
    column: $table.embeddingModelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> transcriptSegmentsRefs(
    Expression<bool> Function($$TranscriptSegmentsTableFilterComposer f) f,
  ) {
    final $$TranscriptSegmentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.transcriptSegments,
      getReferencedColumn: (t) => t.speakerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TranscriptSegmentsTableFilterComposer(
            $db: $db,
            $table: $db.transcriptSegments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> wikiEntriesRefs(
    Expression<bool> Function($$WikiEntriesTableFilterComposer f) f,
  ) {
    final $$WikiEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.speakerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableFilterComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> speakerSamplesRefs(
    Expression<bool> Function($$SpeakerSamplesTableFilterComposer f) f,
  ) {
    final $$SpeakerSamplesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.speakerSamples,
      getReferencedColumn: (t) => t.speakerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakerSamplesTableFilterComposer(
            $db: $db,
            $table: $db.speakerSamples,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> wikiSuggestionsRefs(
    Expression<bool> Function($$WikiSuggestionsTableFilterComposer f) f,
  ) {
    final $$WikiSuggestionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.speakerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableFilterComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SpeakersTableOrderingComposer
    extends Composer<_$AppDatabase, $SpeakersTable> {
  $$SpeakersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isSelf => $composableBuilder(
    column: $table.isSelf,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updateCount => $composableBuilder(
    column: $table.updateCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get embedding => $composableBuilder(
    column: $table.embedding,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get embeddingDim => $composableBuilder(
    column: $table.embeddingDim,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get embeddingModelId => $composableBuilder(
    column: $table.embeddingModelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SpeakersTableAnnotationComposer
    extends Composer<_$AppDatabase, $SpeakersTable> {
  $$SpeakersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get uuid =>
      $composableBuilder(column: $table.uuid, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isSelf =>
      $composableBuilder(column: $table.isSelf, builder: (column) => column);

  GeneratedColumn<int> get updateCount => $composableBuilder(
    column: $table.updateCount,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get embedding =>
      $composableBuilder(column: $table.embedding, builder: (column) => column);

  GeneratedColumn<int> get embeddingDim => $composableBuilder(
    column: $table.embeddingDim,
    builder: (column) => column,
  );

  GeneratedColumn<String> get embeddingModelId => $composableBuilder(
    column: $table.embeddingModelId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => column,
  );

  Expression<T> transcriptSegmentsRefs<T extends Object>(
    Expression<T> Function($$TranscriptSegmentsTableAnnotationComposer a) f,
  ) {
    final $$TranscriptSegmentsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.transcriptSegments,
          getReferencedColumn: (t) => t.speakerId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$TranscriptSegmentsTableAnnotationComposer(
                $db: $db,
                $table: $db.transcriptSegments,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> wikiEntriesRefs<T extends Object>(
    Expression<T> Function($$WikiEntriesTableAnnotationComposer a) f,
  ) {
    final $$WikiEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.speakerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> speakerSamplesRefs<T extends Object>(
    Expression<T> Function($$SpeakerSamplesTableAnnotationComposer a) f,
  ) {
    final $$SpeakerSamplesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.speakerSamples,
      getReferencedColumn: (t) => t.speakerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakerSamplesTableAnnotationComposer(
            $db: $db,
            $table: $db.speakerSamples,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> wikiSuggestionsRefs<T extends Object>(
    Expression<T> Function($$WikiSuggestionsTableAnnotationComposer a) f,
  ) {
    final $$WikiSuggestionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.speakerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SpeakersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SpeakersTable,
          SpeakerRow,
          $$SpeakersTableFilterComposer,
          $$SpeakersTableOrderingComposer,
          $$SpeakersTableAnnotationComposer,
          $$SpeakersTableCreateCompanionBuilder,
          $$SpeakersTableUpdateCompanionBuilder,
          (SpeakerRow, $$SpeakersTableReferences),
          SpeakerRow,
          PrefetchHooks Function({
            bool transcriptSegmentsRefs,
            bool wikiEntriesRefs,
            bool speakerSamplesRefs,
            bool wikiSuggestionsRefs,
          })
        > {
  $$SpeakersTableTableManager(_$AppDatabase db, $SpeakersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SpeakersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SpeakersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SpeakersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> uuid = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<bool> isSelf = const Value.absent(),
                Value<int> updateCount = const Value.absent(),
                Value<Uint8List> embedding = const Value.absent(),
                Value<int> embeddingDim = const Value.absent(),
                Value<String> embeddingModelId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> lastSeenAt = const Value.absent(),
              }) => SpeakersCompanion(
                id: id,
                uuid: uuid,
                displayName: displayName,
                isSelf: isSelf,
                updateCount: updateCount,
                embedding: embedding,
                embeddingDim: embeddingDim,
                embeddingModelId: embeddingModelId,
                createdAt: createdAt,
                lastSeenAt: lastSeenAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String uuid,
                Value<String?> displayName = const Value.absent(),
                Value<bool> isSelf = const Value.absent(),
                Value<int> updateCount = const Value.absent(),
                required Uint8List embedding,
                required int embeddingDim,
                required String embeddingModelId,
                required int createdAt,
                required int lastSeenAt,
              }) => SpeakersCompanion.insert(
                id: id,
                uuid: uuid,
                displayName: displayName,
                isSelf: isSelf,
                updateCount: updateCount,
                embedding: embedding,
                embeddingDim: embeddingDim,
                embeddingModelId: embeddingModelId,
                createdAt: createdAt,
                lastSeenAt: lastSeenAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SpeakersTable, SpeakerRow>(table),
                  $$SpeakersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                transcriptSegmentsRefs = false,
                wikiEntriesRefs = false,
                speakerSamplesRefs = false,
                wikiSuggestionsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (transcriptSegmentsRefs) db.transcriptSegments,
                    if (wikiEntriesRefs) db.wikiEntries,
                    if (speakerSamplesRefs) db.speakerSamples,
                    if (wikiSuggestionsRefs) db.wikiSuggestions,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (transcriptSegmentsRefs)
                        await $_getPrefetchedDataByColumns<
                          SpeakerRow,
                          $SpeakersTable,
                          TranscriptSegmentRow,
                          $TranscriptSegmentsTable
                        >(
                          currentTable: table,
                          referencedTable: $$SpeakersTableReferences
                              ._transcriptSegmentsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SpeakersTableReferences(
                                db,
                                table,
                                p0,
                              ).transcriptSegmentsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'speaker_id',
                          typedResults: items,
                        ),
                      if (wikiEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          SpeakerRow,
                          $SpeakersTable,
                          WikiEntryRow,
                          $WikiEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$SpeakersTableReferences
                              ._wikiEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SpeakersTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'speaker_id',
                          typedResults: items,
                        ),
                      if (speakerSamplesRefs)
                        await $_getPrefetchedDataByColumns<
                          SpeakerRow,
                          $SpeakersTable,
                          SpeakerSampleRow,
                          $SpeakerSamplesTable
                        >(
                          currentTable: table,
                          referencedTable: $$SpeakersTableReferences
                              ._speakerSamplesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SpeakersTableReferences(
                                db,
                                table,
                                p0,
                              ).speakerSamplesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'speaker_id',
                          typedResults: items,
                        ),
                      if (wikiSuggestionsRefs)
                        await $_getPrefetchedDataByColumns<
                          SpeakerRow,
                          $SpeakersTable,
                          WikiSuggestionRow,
                          $WikiSuggestionsTable
                        >(
                          currentTable: table,
                          referencedTable: $$SpeakersTableReferences
                              ._wikiSuggestionsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SpeakersTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiSuggestionsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'speaker_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$SpeakersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SpeakersTable,
      SpeakerRow,
      $$SpeakersTableFilterComposer,
      $$SpeakersTableOrderingComposer,
      $$SpeakersTableAnnotationComposer,
      $$SpeakersTableCreateCompanionBuilder,
      $$SpeakersTableUpdateCompanionBuilder,
      (SpeakerRow, $$SpeakersTableReferences),
      SpeakerRow,
      PrefetchHooks Function({
        bool transcriptSegmentsRefs,
        bool wikiEntriesRefs,
        bool speakerSamplesRefs,
        bool wikiSuggestionsRefs,
      })
    >;
typedef $$TranscriptSegmentsTableCreateCompanionBuilder =
    TranscriptSegmentsCompanion Function({
      Value<int> id,
      required int recordingId,
      required int idx,
      required int startMs,
      required int endMs,
      required String rawText,
      Value<String?> cleanedText,
      Value<int?> speakerId,
      Value<double?> confidence,
      Value<bool> isGap,
      required SegmentSource source,
    });
typedef $$TranscriptSegmentsTableUpdateCompanionBuilder =
    TranscriptSegmentsCompanion Function({
      Value<int> id,
      Value<int> recordingId,
      Value<int> idx,
      Value<int> startMs,
      Value<int> endMs,
      Value<String> rawText,
      Value<String?> cleanedText,
      Value<int?> speakerId,
      Value<double?> confidence,
      Value<bool> isGap,
      Value<SegmentSource> source,
    });

final class $$TranscriptSegmentsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $TranscriptSegmentsTable,
          TranscriptSegmentRow
        > {
  $$TranscriptSegmentsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $RecordingsTable _recordingIdTable(_$AppDatabase db) => db.recordings
      .createAlias('transcript_segments__recording_id__recordings__id');

  $$RecordingsTableProcessedTableManager get recordingId {
    final $_column = $_itemColumn<int>('recording_id')!;

    final manager = $$RecordingsTableTableManager(
      $_db,
      $_db.recordings,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_recordingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $SpeakersTable _speakerIdTable(_$AppDatabase db) =>
      db.speakers.createAlias('transcript_segments__speaker_id__speakers__id');

  $$SpeakersTableProcessedTableManager? get speakerId {
    final $_column = $_itemColumn<int>('speaker_id');
    if ($_column == null) return null;
    final manager = $$SpeakersTableTableManager(
      $_db,
      $_db.speakers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_speakerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$WikiLinksTable, List<WikiLinkRow>>
  _wikiLinksRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiLinks,
    aliasName: 'transcript_segments__id__wiki_links__segment_id',
  );

  $$WikiLinksTableProcessedTableManager get wikiLinksRefs {
    final manager = $$WikiLinksTableTableManager(
      $_db,
      $_db.wikiLinks,
    ).filter((f) => f.segmentId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_wikiLinksRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$TranscriptSegmentsTableFilterComposer
    extends Composer<_$AppDatabase, $TranscriptSegmentsTable> {
  $$TranscriptSegmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get idx => $composableBuilder(
    column: $table.idx,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rawText => $composableBuilder(
    column: $table.rawText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cleanedText => $composableBuilder(
    column: $table.cleanedText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isGap => $composableBuilder(
    column: $table.isGap,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<SegmentSource, SegmentSource, String>
  get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  $$RecordingsTableFilterComposer get recordingId {
    final $$RecordingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableFilterComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SpeakersTableFilterComposer get speakerId {
    final $$SpeakersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableFilterComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> wikiLinksRefs(
    Expression<bool> Function($$WikiLinksTableFilterComposer f) f,
  ) {
    final $$WikiLinksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.segmentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableFilterComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TranscriptSegmentsTableOrderingComposer
    extends Composer<_$AppDatabase, $TranscriptSegmentsTable> {
  $$TranscriptSegmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get idx => $composableBuilder(
    column: $table.idx,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rawText => $composableBuilder(
    column: $table.rawText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cleanedText => $composableBuilder(
    column: $table.cleanedText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isGap => $composableBuilder(
    column: $table.isGap,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  $$RecordingsTableOrderingComposer get recordingId {
    final $$RecordingsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableOrderingComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SpeakersTableOrderingComposer get speakerId {
    final $$SpeakersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableOrderingComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TranscriptSegmentsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TranscriptSegmentsTable> {
  $$TranscriptSegmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get idx =>
      $composableBuilder(column: $table.idx, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  GeneratedColumn<String> get rawText =>
      $composableBuilder(column: $table.rawText, builder: (column) => column);

  GeneratedColumn<String> get cleanedText => $composableBuilder(
    column: $table.cleanedText,
    builder: (column) => column,
  );

  GeneratedColumn<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get isGap =>
      $composableBuilder(column: $table.isGap, builder: (column) => column);

  GeneratedColumnWithTypeConverter<SegmentSource, String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  $$RecordingsTableAnnotationComposer get recordingId {
    final $$RecordingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableAnnotationComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SpeakersTableAnnotationComposer get speakerId {
    final $$SpeakersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableAnnotationComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> wikiLinksRefs<T extends Object>(
    Expression<T> Function($$WikiLinksTableAnnotationComposer a) f,
  ) {
    final $$WikiLinksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.segmentId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TranscriptSegmentsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TranscriptSegmentsTable,
          TranscriptSegmentRow,
          $$TranscriptSegmentsTableFilterComposer,
          $$TranscriptSegmentsTableOrderingComposer,
          $$TranscriptSegmentsTableAnnotationComposer,
          $$TranscriptSegmentsTableCreateCompanionBuilder,
          $$TranscriptSegmentsTableUpdateCompanionBuilder,
          (TranscriptSegmentRow, $$TranscriptSegmentsTableReferences),
          TranscriptSegmentRow,
          PrefetchHooks Function({
            bool recordingId,
            bool speakerId,
            bool wikiLinksRefs,
          })
        > {
  $$TranscriptSegmentsTableTableManager(
    _$AppDatabase db,
    $TranscriptSegmentsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TranscriptSegmentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TranscriptSegmentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TranscriptSegmentsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> recordingId = const Value.absent(),
                Value<int> idx = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<String> rawText = const Value.absent(),
                Value<String?> cleanedText = const Value.absent(),
                Value<int?> speakerId = const Value.absent(),
                Value<double?> confidence = const Value.absent(),
                Value<bool> isGap = const Value.absent(),
                Value<SegmentSource> source = const Value.absent(),
              }) => TranscriptSegmentsCompanion(
                id: id,
                recordingId: recordingId,
                idx: idx,
                startMs: startMs,
                endMs: endMs,
                rawText: rawText,
                cleanedText: cleanedText,
                speakerId: speakerId,
                confidence: confidence,
                isGap: isGap,
                source: source,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int recordingId,
                required int idx,
                required int startMs,
                required int endMs,
                required String rawText,
                Value<String?> cleanedText = const Value.absent(),
                Value<int?> speakerId = const Value.absent(),
                Value<double?> confidence = const Value.absent(),
                Value<bool> isGap = const Value.absent(),
                required SegmentSource source,
              }) => TranscriptSegmentsCompanion.insert(
                id: id,
                recordingId: recordingId,
                idx: idx,
                startMs: startMs,
                endMs: endMs,
                rawText: rawText,
                cleanedText: cleanedText,
                speakerId: speakerId,
                confidence: confidence,
                isGap: isGap,
                source: source,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TranscriptSegmentsTable, TranscriptSegmentRow>(
                    table,
                  ),
                  $$TranscriptSegmentsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                recordingId = false,
                speakerId = false,
                wikiLinksRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [if (wikiLinksRefs) db.wikiLinks],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (recordingId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.recordingId,
                                    referencedTable:
                                        $$TranscriptSegmentsTableReferences
                                            ._recordingIdTable(db),
                                    referencedColumn:
                                        $$TranscriptSegmentsTableReferences
                                            ._recordingIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }
                        if (speakerId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.speakerId,
                                    referencedTable:
                                        $$TranscriptSegmentsTableReferences
                                            ._speakerIdTable(db),
                                    referencedColumn:
                                        $$TranscriptSegmentsTableReferences
                                            ._speakerIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (wikiLinksRefs)
                        await $_getPrefetchedDataByColumns<
                          TranscriptSegmentRow,
                          $TranscriptSegmentsTable,
                          WikiLinkRow,
                          $WikiLinksTable
                        >(
                          currentTable: table,
                          referencedTable: $$TranscriptSegmentsTableReferences
                              ._wikiLinksRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$TranscriptSegmentsTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiLinksRefs,
                          currentColumn: 'id',
                          referencedColumn: 'segment_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$TranscriptSegmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TranscriptSegmentsTable,
      TranscriptSegmentRow,
      $$TranscriptSegmentsTableFilterComposer,
      $$TranscriptSegmentsTableOrderingComposer,
      $$TranscriptSegmentsTableAnnotationComposer,
      $$TranscriptSegmentsTableCreateCompanionBuilder,
      $$TranscriptSegmentsTableUpdateCompanionBuilder,
      (TranscriptSegmentRow, $$TranscriptSegmentsTableReferences),
      TranscriptSegmentRow,
      PrefetchHooks Function({
        bool recordingId,
        bool speakerId,
        bool wikiLinksRefs,
      })
    >;
typedef $$NotesTableCreateCompanionBuilder =
    NotesCompanion Function({
      Value<int> id,
      required String uuid,
      Value<int?> recordingId,
      required String title,
      required String body,
      required NoteKind kind,
      Value<String?> generatedBy,
      Value<String?> generatedOn,
      Value<int?> generatedAt,
      required int createdAt,
      required int updatedAt,
    });
typedef $$NotesTableUpdateCompanionBuilder =
    NotesCompanion Function({
      Value<int> id,
      Value<String> uuid,
      Value<int?> recordingId,
      Value<String> title,
      Value<String> body,
      Value<NoteKind> kind,
      Value<String?> generatedBy,
      Value<String?> generatedOn,
      Value<int?> generatedAt,
      Value<int> createdAt,
      Value<int> updatedAt,
    });

final class $$NotesTableReferences
    extends BaseReferences<_$AppDatabase, $NotesTable, NoteRow> {
  $$NotesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $RecordingsTable _recordingIdTable(_$AppDatabase db) =>
      db.recordings.createAlias('notes__recording_id__recordings__id');

  $$RecordingsTableProcessedTableManager? get recordingId {
    final $_column = $_itemColumn<int>('recording_id');
    if ($_column == null) return null;
    final manager = $$RecordingsTableTableManager(
      $_db,
      $_db.recordings,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_recordingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$WikiLinksTable, List<WikiLinkRow>>
  _wikiLinksRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiLinks,
    aliasName: 'notes__id__wiki_links__note_id',
  );

  $$WikiLinksTableProcessedTableManager get wikiLinksRefs {
    final manager = $$WikiLinksTableTableManager(
      $_db,
      $_db.wikiLinks,
    ).filter((f) => f.noteId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_wikiLinksRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PassageEmbeddingsTable, List<PassageEmbeddingRow>>
  _passageEmbeddingsRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.passageEmbeddings,
        aliasName: 'notes__id__passage_embeddings__note_id',
      );

  $$PassageEmbeddingsTableProcessedTableManager get passageEmbeddingsRefs {
    final manager = $$PassageEmbeddingsTableTableManager(
      $_db,
      $_db.passageEmbeddings,
    ).filter((f) => f.noteId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _passageEmbeddingsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$NotesTableFilterComposer extends Composer<_$AppDatabase, $NotesTable> {
  $$NotesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<NoteKind, NoteKind, String> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get generatedBy => $composableBuilder(
    column: $table.generatedBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get generatedOn => $composableBuilder(
    column: $table.generatedOn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get generatedAt => $composableBuilder(
    column: $table.generatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$RecordingsTableFilterComposer get recordingId {
    final $$RecordingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableFilterComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> wikiLinksRefs(
    Expression<bool> Function($$WikiLinksTableFilterComposer f) f,
  ) {
    final $$WikiLinksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.noteId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableFilterComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> passageEmbeddingsRefs(
    Expression<bool> Function($$PassageEmbeddingsTableFilterComposer f) f,
  ) {
    final $$PassageEmbeddingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.passageEmbeddings,
      getReferencedColumn: (t) => t.noteId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PassageEmbeddingsTableFilterComposer(
            $db: $db,
            $table: $db.passageEmbeddings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$NotesTableOrderingComposer
    extends Composer<_$AppDatabase, $NotesTable> {
  $$NotesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get generatedBy => $composableBuilder(
    column: $table.generatedBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get generatedOn => $composableBuilder(
    column: $table.generatedOn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get generatedAt => $composableBuilder(
    column: $table.generatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$RecordingsTableOrderingComposer get recordingId {
    final $$RecordingsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableOrderingComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$NotesTableAnnotationComposer
    extends Composer<_$AppDatabase, $NotesTable> {
  $$NotesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get uuid =>
      $composableBuilder(column: $table.uuid, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumnWithTypeConverter<NoteKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get generatedBy => $composableBuilder(
    column: $table.generatedBy,
    builder: (column) => column,
  );

  GeneratedColumn<String> get generatedOn => $composableBuilder(
    column: $table.generatedOn,
    builder: (column) => column,
  );

  GeneratedColumn<int> get generatedAt => $composableBuilder(
    column: $table.generatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$RecordingsTableAnnotationComposer get recordingId {
    final $$RecordingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableAnnotationComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> wikiLinksRefs<T extends Object>(
    Expression<T> Function($$WikiLinksTableAnnotationComposer a) f,
  ) {
    final $$WikiLinksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.noteId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> passageEmbeddingsRefs<T extends Object>(
    Expression<T> Function($$PassageEmbeddingsTableAnnotationComposer a) f,
  ) {
    final $$PassageEmbeddingsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.passageEmbeddings,
          getReferencedColumn: (t) => t.noteId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$PassageEmbeddingsTableAnnotationComposer(
                $db: $db,
                $table: $db.passageEmbeddings,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$NotesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $NotesTable,
          NoteRow,
          $$NotesTableFilterComposer,
          $$NotesTableOrderingComposer,
          $$NotesTableAnnotationComposer,
          $$NotesTableCreateCompanionBuilder,
          $$NotesTableUpdateCompanionBuilder,
          (NoteRow, $$NotesTableReferences),
          NoteRow,
          PrefetchHooks Function({
            bool recordingId,
            bool wikiLinksRefs,
            bool passageEmbeddingsRefs,
          })
        > {
  $$NotesTableTableManager(_$AppDatabase db, $NotesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$NotesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$NotesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$NotesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> uuid = const Value.absent(),
                Value<int?> recordingId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<NoteKind> kind = const Value.absent(),
                Value<String?> generatedBy = const Value.absent(),
                Value<String?> generatedOn = const Value.absent(),
                Value<int?> generatedAt = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
              }) => NotesCompanion(
                id: id,
                uuid: uuid,
                recordingId: recordingId,
                title: title,
                body: body,
                kind: kind,
                generatedBy: generatedBy,
                generatedOn: generatedOn,
                generatedAt: generatedAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String uuid,
                Value<int?> recordingId = const Value.absent(),
                required String title,
                required String body,
                required NoteKind kind,
                Value<String?> generatedBy = const Value.absent(),
                Value<String?> generatedOn = const Value.absent(),
                Value<int?> generatedAt = const Value.absent(),
                required int createdAt,
                required int updatedAt,
              }) => NotesCompanion.insert(
                id: id,
                uuid: uuid,
                recordingId: recordingId,
                title: title,
                body: body,
                kind: kind,
                generatedBy: generatedBy,
                generatedOn: generatedOn,
                generatedAt: generatedAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$NotesTable, NoteRow>(table),
                  $$NotesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                recordingId = false,
                wikiLinksRefs = false,
                passageEmbeddingsRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (wikiLinksRefs) db.wikiLinks,
                    if (passageEmbeddingsRefs) db.passageEmbeddings,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (recordingId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.recordingId,
                                    referencedTable: $$NotesTableReferences
                                        ._recordingIdTable(db),
                                    referencedColumn: $$NotesTableReferences
                                        ._recordingIdTable(db)
                                        .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (wikiLinksRefs)
                        await $_getPrefetchedDataByColumns<
                          NoteRow,
                          $NotesTable,
                          WikiLinkRow,
                          $WikiLinksTable
                        >(
                          currentTable: table,
                          referencedTable: $$NotesTableReferences
                              ._wikiLinksRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$NotesTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiLinksRefs,
                          currentColumn: 'id',
                          referencedColumn: 'note_id',
                          typedResults: items,
                        ),
                      if (passageEmbeddingsRefs)
                        await $_getPrefetchedDataByColumns<
                          NoteRow,
                          $NotesTable,
                          PassageEmbeddingRow,
                          $PassageEmbeddingsTable
                        >(
                          currentTable: table,
                          referencedTable: $$NotesTableReferences
                              ._passageEmbeddingsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$NotesTableReferences(
                                db,
                                table,
                                p0,
                              ).passageEmbeddingsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'note_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$NotesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $NotesTable,
      NoteRow,
      $$NotesTableFilterComposer,
      $$NotesTableOrderingComposer,
      $$NotesTableAnnotationComposer,
      $$NotesTableCreateCompanionBuilder,
      $$NotesTableUpdateCompanionBuilder,
      (NoteRow, $$NotesTableReferences),
      NoteRow,
      PrefetchHooks Function({
        bool recordingId,
        bool wikiLinksRefs,
        bool passageEmbeddingsRefs,
      })
    >;
typedef $SegmentSearchCreateCompanionBuilder =
    SegmentSearchCompanion Function({Value<String?> body, Value<int> rowid});
typedef $SegmentSearchUpdateCompanionBuilder =
    SegmentSearchCompanion Function({Value<String?> body, Value<int> rowid});

class $SegmentSearchFilterComposer
    extends Composer<_$AppDatabase, SegmentSearch> {
  $SegmentSearchFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );
}

class $SegmentSearchOrderingComposer
    extends Composer<_$AppDatabase, SegmentSearch> {
  $SegmentSearchOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );
}

class $SegmentSearchAnnotationComposer
    extends Composer<_$AppDatabase, SegmentSearch> {
  $SegmentSearchAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);
}

class $SegmentSearchTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          SegmentSearch,
          SegmentSearchData,
          $SegmentSearchFilterComposer,
          $SegmentSearchOrderingComposer,
          $SegmentSearchAnnotationComposer,
          $SegmentSearchCreateCompanionBuilder,
          $SegmentSearchUpdateCompanionBuilder,
          (
            SegmentSearchData,
            BaseReferences<_$AppDatabase, SegmentSearch, SegmentSearchData>,
          ),
          SegmentSearchData,
          PrefetchHooks Function()
        > {
  $SegmentSearchTableManager(_$AppDatabase db, SegmentSearch table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $SegmentSearchFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $SegmentSearchOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $SegmentSearchAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SegmentSearchCompanion(body: body, rowid: rowid),
          createCompanionCallback:
              ({
                Value<String?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SegmentSearchCompanion.insert(body: body, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<SegmentSearch, SegmentSearchData>(table),
                  BaseReferences<
                    _$AppDatabase,
                    SegmentSearch,
                    SegmentSearchData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $SegmentSearchProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      SegmentSearch,
      SegmentSearchData,
      $SegmentSearchFilterComposer,
      $SegmentSearchOrderingComposer,
      $SegmentSearchAnnotationComposer,
      $SegmentSearchCreateCompanionBuilder,
      $SegmentSearchUpdateCompanionBuilder,
      (
        SegmentSearchData,
        BaseReferences<_$AppDatabase, SegmentSearch, SegmentSearchData>,
      ),
      SegmentSearchData,
      PrefetchHooks Function()
    >;
typedef $NoteSearchCreateCompanionBuilder =
    NoteSearchCompanion Function({Value<String?> body, Value<int> rowid});
typedef $NoteSearchUpdateCompanionBuilder =
    NoteSearchCompanion Function({Value<String?> body, Value<int> rowid});

class $NoteSearchFilterComposer extends Composer<_$AppDatabase, NoteSearch> {
  $NoteSearchFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );
}

class $NoteSearchOrderingComposer extends Composer<_$AppDatabase, NoteSearch> {
  $NoteSearchOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );
}

class $NoteSearchAnnotationComposer
    extends Composer<_$AppDatabase, NoteSearch> {
  $NoteSearchAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);
}

class $NoteSearchTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          NoteSearch,
          NoteSearchData,
          $NoteSearchFilterComposer,
          $NoteSearchOrderingComposer,
          $NoteSearchAnnotationComposer,
          $NoteSearchCreateCompanionBuilder,
          $NoteSearchUpdateCompanionBuilder,
          (
            NoteSearchData,
            BaseReferences<_$AppDatabase, NoteSearch, NoteSearchData>,
          ),
          NoteSearchData,
          PrefetchHooks Function()
        > {
  $NoteSearchTableManager(_$AppDatabase db, NoteSearch table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $NoteSearchFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $NoteSearchOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $NoteSearchAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => NoteSearchCompanion(body: body, rowid: rowid),
          createCompanionCallback:
              ({
                Value<String?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => NoteSearchCompanion.insert(body: body, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<NoteSearch, NoteSearchData>(table),
                  BaseReferences<_$AppDatabase, NoteSearch, NoteSearchData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $NoteSearchProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      NoteSearch,
      NoteSearchData,
      $NoteSearchFilterComposer,
      $NoteSearchOrderingComposer,
      $NoteSearchAnnotationComposer,
      $NoteSearchCreateCompanionBuilder,
      $NoteSearchUpdateCompanionBuilder,
      (
        NoteSearchData,
        BaseReferences<_$AppDatabase, NoteSearch, NoteSearchData>,
      ),
      NoteSearchData,
      PrefetchHooks Function()
    >;
typedef $$WikiEntriesTableCreateCompanionBuilder =
    WikiEntriesCompanion Function({
      Value<int> id,
      required String uuid,
      required WikiKind kind,
      required String canonicalName,
      required String slug,
      Value<String?> summary,
      Value<String> body,
      Value<int?> speakerId,
      Value<bool> autoGenerated,
      Value<String?> generatedBy,
      Value<int?> sourceWatermark,
      required int createdAt,
      required int updatedAt,
    });
typedef $$WikiEntriesTableUpdateCompanionBuilder =
    WikiEntriesCompanion Function({
      Value<int> id,
      Value<String> uuid,
      Value<WikiKind> kind,
      Value<String> canonicalName,
      Value<String> slug,
      Value<String?> summary,
      Value<String> body,
      Value<int?> speakerId,
      Value<bool> autoGenerated,
      Value<String?> generatedBy,
      Value<int?> sourceWatermark,
      Value<int> createdAt,
      Value<int> updatedAt,
    });

final class $$WikiEntriesTableReferences
    extends BaseReferences<_$AppDatabase, $WikiEntriesTable, WikiEntryRow> {
  $$WikiEntriesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $SpeakersTable _speakerIdTable(_$AppDatabase db) =>
      db.speakers.createAlias('wiki_entries__speaker_id__speakers__id');

  $$SpeakersTableProcessedTableManager? get speakerId {
    final $_column = $_itemColumn<int>('speaker_id');
    if ($_column == null) return null;
    final manager = $$SpeakersTableTableManager(
      $_db,
      $_db.speakers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_speakerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$WikiAliasesTable, List<WikiAliasRow>>
  _wikiAliasesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiAliases,
    aliasName: 'wiki_entries__id__wiki_aliases__entry_id',
  );

  $$WikiAliasesTableProcessedTableManager get wikiAliasesRefs {
    final manager = $$WikiAliasesTableTableManager(
      $_db,
      $_db.wikiAliases,
    ).filter((f) => f.entryId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_wikiAliasesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$WikiLinksTable, List<WikiLinkRow>>
  _wikiLinksRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiLinks,
    aliasName: 'wiki_entries__id__wiki_links__entry_id',
  );

  $$WikiLinksTableProcessedTableManager get wikiLinksRefs {
    final manager = $$WikiLinksTableTableManager(
      $_db,
      $_db.wikiLinks,
    ).filter((f) => f.entryId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_wikiLinksRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$WikiSuggestionsTable, List<WikiSuggestionRow>>
  _suggestionsTargetingTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiSuggestions,
    aliasName: 'wiki_entries__id__wiki_suggestions__target_entry_id',
  );

  $$WikiSuggestionsTableProcessedTableManager get suggestionsTargeting {
    final manager = $$WikiSuggestionsTableTableManager(
      $_db,
      $_db.wikiSuggestions,
    ).filter((f) => f.targetEntryId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _suggestionsTargetingTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$WikiSuggestionsTable, List<WikiSuggestionRow>>
  _suggestionsAbsorbingTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.wikiSuggestions,
    aliasName: 'wiki_entries__id__wiki_suggestions__source_entry_id',
  );

  $$WikiSuggestionsTableProcessedTableManager get suggestionsAbsorbing {
    final manager = $$WikiSuggestionsTableTableManager(
      $_db,
      $_db.wikiSuggestions,
    ).filter((f) => f.sourceEntryId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _suggestionsAbsorbingTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$WikiEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $WikiEntriesTable> {
  $$WikiEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<WikiKind, WikiKind, String> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get canonicalName => $composableBuilder(
    column: $table.canonicalName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get slug => $composableBuilder(
    column: $table.slug,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get summary => $composableBuilder(
    column: $table.summary,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get autoGenerated => $composableBuilder(
    column: $table.autoGenerated,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get generatedBy => $composableBuilder(
    column: $table.generatedBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sourceWatermark => $composableBuilder(
    column: $table.sourceWatermark,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$SpeakersTableFilterComposer get speakerId {
    final $$SpeakersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableFilterComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> wikiAliasesRefs(
    Expression<bool> Function($$WikiAliasesTableFilterComposer f) f,
  ) {
    final $$WikiAliasesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiAliases,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiAliasesTableFilterComposer(
            $db: $db,
            $table: $db.wikiAliases,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> wikiLinksRefs(
    Expression<bool> Function($$WikiLinksTableFilterComposer f) f,
  ) {
    final $$WikiLinksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableFilterComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> suggestionsTargeting(
    Expression<bool> Function($$WikiSuggestionsTableFilterComposer f) f,
  ) {
    final $$WikiSuggestionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.targetEntryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableFilterComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> suggestionsAbsorbing(
    Expression<bool> Function($$WikiSuggestionsTableFilterComposer f) f,
  ) {
    final $$WikiSuggestionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.sourceEntryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableFilterComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$WikiEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $WikiEntriesTable> {
  $$WikiEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uuid => $composableBuilder(
    column: $table.uuid,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get canonicalName => $composableBuilder(
    column: $table.canonicalName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get slug => $composableBuilder(
    column: $table.slug,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get summary => $composableBuilder(
    column: $table.summary,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get autoGenerated => $composableBuilder(
    column: $table.autoGenerated,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get generatedBy => $composableBuilder(
    column: $table.generatedBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sourceWatermark => $composableBuilder(
    column: $table.sourceWatermark,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$SpeakersTableOrderingComposer get speakerId {
    final $$SpeakersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableOrderingComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $WikiEntriesTable> {
  $$WikiEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get uuid =>
      $composableBuilder(column: $table.uuid, builder: (column) => column);

  GeneratedColumnWithTypeConverter<WikiKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get canonicalName => $composableBuilder(
    column: $table.canonicalName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get slug =>
      $composableBuilder(column: $table.slug, builder: (column) => column);

  GeneratedColumn<String> get summary =>
      $composableBuilder(column: $table.summary, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<bool> get autoGenerated => $composableBuilder(
    column: $table.autoGenerated,
    builder: (column) => column,
  );

  GeneratedColumn<String> get generatedBy => $composableBuilder(
    column: $table.generatedBy,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sourceWatermark => $composableBuilder(
    column: $table.sourceWatermark,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$SpeakersTableAnnotationComposer get speakerId {
    final $$SpeakersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableAnnotationComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> wikiAliasesRefs<T extends Object>(
    Expression<T> Function($$WikiAliasesTableAnnotationComposer a) f,
  ) {
    final $$WikiAliasesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiAliases,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiAliasesTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiAliases,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> wikiLinksRefs<T extends Object>(
    Expression<T> Function($$WikiLinksTableAnnotationComposer a) f,
  ) {
    final $$WikiLinksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiLinks,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiLinksTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiLinks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> suggestionsTargeting<T extends Object>(
    Expression<T> Function($$WikiSuggestionsTableAnnotationComposer a) f,
  ) {
    final $$WikiSuggestionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.targetEntryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> suggestionsAbsorbing<T extends Object>(
    Expression<T> Function($$WikiSuggestionsTableAnnotationComposer a) f,
  ) {
    final $$WikiSuggestionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.wikiSuggestions,
      getReferencedColumn: (t) => t.sourceEntryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiSuggestionsTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiSuggestions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$WikiEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WikiEntriesTable,
          WikiEntryRow,
          $$WikiEntriesTableFilterComposer,
          $$WikiEntriesTableOrderingComposer,
          $$WikiEntriesTableAnnotationComposer,
          $$WikiEntriesTableCreateCompanionBuilder,
          $$WikiEntriesTableUpdateCompanionBuilder,
          (WikiEntryRow, $$WikiEntriesTableReferences),
          WikiEntryRow,
          PrefetchHooks Function({
            bool speakerId,
            bool wikiAliasesRefs,
            bool wikiLinksRefs,
            bool suggestionsTargeting,
            bool suggestionsAbsorbing,
          })
        > {
  $$WikiEntriesTableTableManager(_$AppDatabase db, $WikiEntriesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WikiEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WikiEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WikiEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> uuid = const Value.absent(),
                Value<WikiKind> kind = const Value.absent(),
                Value<String> canonicalName = const Value.absent(),
                Value<String> slug = const Value.absent(),
                Value<String?> summary = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<int?> speakerId = const Value.absent(),
                Value<bool> autoGenerated = const Value.absent(),
                Value<String?> generatedBy = const Value.absent(),
                Value<int?> sourceWatermark = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
              }) => WikiEntriesCompanion(
                id: id,
                uuid: uuid,
                kind: kind,
                canonicalName: canonicalName,
                slug: slug,
                summary: summary,
                body: body,
                speakerId: speakerId,
                autoGenerated: autoGenerated,
                generatedBy: generatedBy,
                sourceWatermark: sourceWatermark,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String uuid,
                required WikiKind kind,
                required String canonicalName,
                required String slug,
                Value<String?> summary = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<int?> speakerId = const Value.absent(),
                Value<bool> autoGenerated = const Value.absent(),
                Value<String?> generatedBy = const Value.absent(),
                Value<int?> sourceWatermark = const Value.absent(),
                required int createdAt,
                required int updatedAt,
              }) => WikiEntriesCompanion.insert(
                id: id,
                uuid: uuid,
                kind: kind,
                canonicalName: canonicalName,
                slug: slug,
                summary: summary,
                body: body,
                speakerId: speakerId,
                autoGenerated: autoGenerated,
                generatedBy: generatedBy,
                sourceWatermark: sourceWatermark,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WikiEntriesTable, WikiEntryRow>(table),
                  $$WikiEntriesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                speakerId = false,
                wikiAliasesRefs = false,
                wikiLinksRefs = false,
                suggestionsTargeting = false,
                suggestionsAbsorbing = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (wikiAliasesRefs) db.wikiAliases,
                    if (wikiLinksRefs) db.wikiLinks,
                    if (suggestionsTargeting) db.wikiSuggestions,
                    if (suggestionsAbsorbing) db.wikiSuggestions,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (speakerId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.speakerId,
                                    referencedTable:
                                        $$WikiEntriesTableReferences
                                            ._speakerIdTable(db),
                                    referencedColumn:
                                        $$WikiEntriesTableReferences
                                            ._speakerIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (wikiAliasesRefs)
                        await $_getPrefetchedDataByColumns<
                          WikiEntryRow,
                          $WikiEntriesTable,
                          WikiAliasRow,
                          $WikiAliasesTable
                        >(
                          currentTable: table,
                          referencedTable: $$WikiEntriesTableReferences
                              ._wikiAliasesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WikiEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiAliasesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'entry_id',
                          typedResults: items,
                        ),
                      if (wikiLinksRefs)
                        await $_getPrefetchedDataByColumns<
                          WikiEntryRow,
                          $WikiEntriesTable,
                          WikiLinkRow,
                          $WikiLinksTable
                        >(
                          currentTable: table,
                          referencedTable: $$WikiEntriesTableReferences
                              ._wikiLinksRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WikiEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).wikiLinksRefs,
                          currentColumn: 'id',
                          referencedColumn: 'entry_id',
                          typedResults: items,
                        ),
                      if (suggestionsTargeting)
                        await $_getPrefetchedDataByColumns<
                          WikiEntryRow,
                          $WikiEntriesTable,
                          WikiSuggestionRow,
                          $WikiSuggestionsTable
                        >(
                          currentTable: table,
                          referencedTable: $$WikiEntriesTableReferences
                              ._suggestionsTargetingTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WikiEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).suggestionsTargeting,
                          currentColumn: 'id',
                          referencedColumn: 'target_entry_id',
                          typedResults: items,
                        ),
                      if (suggestionsAbsorbing)
                        await $_getPrefetchedDataByColumns<
                          WikiEntryRow,
                          $WikiEntriesTable,
                          WikiSuggestionRow,
                          $WikiSuggestionsTable
                        >(
                          currentTable: table,
                          referencedTable: $$WikiEntriesTableReferences
                              ._suggestionsAbsorbingTable(db),
                          managerFromTypedResult: (p0) =>
                              $$WikiEntriesTableReferences(
                                db,
                                table,
                                p0,
                              ).suggestionsAbsorbing,
                          currentColumn: 'id',
                          referencedColumn: 'source_entry_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$WikiEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WikiEntriesTable,
      WikiEntryRow,
      $$WikiEntriesTableFilterComposer,
      $$WikiEntriesTableOrderingComposer,
      $$WikiEntriesTableAnnotationComposer,
      $$WikiEntriesTableCreateCompanionBuilder,
      $$WikiEntriesTableUpdateCompanionBuilder,
      (WikiEntryRow, $$WikiEntriesTableReferences),
      WikiEntryRow,
      PrefetchHooks Function({
        bool speakerId,
        bool wikiAliasesRefs,
        bool wikiLinksRefs,
        bool suggestionsTargeting,
        bool suggestionsAbsorbing,
      })
    >;
typedef $WikiSearchCreateCompanionBuilder =
    WikiSearchCompanion Function({Value<String?> body, Value<int> rowid});
typedef $WikiSearchUpdateCompanionBuilder =
    WikiSearchCompanion Function({Value<String?> body, Value<int> rowid});

class $WikiSearchFilterComposer extends Composer<_$AppDatabase, WikiSearch> {
  $WikiSearchFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );
}

class $WikiSearchOrderingComposer extends Composer<_$AppDatabase, WikiSearch> {
  $WikiSearchOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );
}

class $WikiSearchAnnotationComposer
    extends Composer<_$AppDatabase, WikiSearch> {
  $WikiSearchAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);
}

class $WikiSearchTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          WikiSearch,
          WikiSearchData,
          $WikiSearchFilterComposer,
          $WikiSearchOrderingComposer,
          $WikiSearchAnnotationComposer,
          $WikiSearchCreateCompanionBuilder,
          $WikiSearchUpdateCompanionBuilder,
          (
            WikiSearchData,
            BaseReferences<_$AppDatabase, WikiSearch, WikiSearchData>,
          ),
          WikiSearchData,
          PrefetchHooks Function()
        > {
  $WikiSearchTableManager(_$AppDatabase db, WikiSearch table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $WikiSearchFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $WikiSearchOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $WikiSearchAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WikiSearchCompanion(body: body, rowid: rowid),
          createCompanionCallback:
              ({
                Value<String?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WikiSearchCompanion.insert(body: body, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<WikiSearch, WikiSearchData>(table),
                  BaseReferences<_$AppDatabase, WikiSearch, WikiSearchData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $WikiSearchProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      WikiSearch,
      WikiSearchData,
      $WikiSearchFilterComposer,
      $WikiSearchOrderingComposer,
      $WikiSearchAnnotationComposer,
      $WikiSearchCreateCompanionBuilder,
      $WikiSearchUpdateCompanionBuilder,
      (
        WikiSearchData,
        BaseReferences<_$AppDatabase, WikiSearch, WikiSearchData>,
      ),
      WikiSearchData,
      PrefetchHooks Function()
    >;
typedef $AliasSearchCreateCompanionBuilder =
    AliasSearchCompanion Function({Value<String?> alias, Value<int> rowid});
typedef $AliasSearchUpdateCompanionBuilder =
    AliasSearchCompanion Function({Value<String?> alias, Value<int> rowid});

class $AliasSearchFilterComposer extends Composer<_$AppDatabase, AliasSearch> {
  $AliasSearchFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get alias => $composableBuilder(
    column: $table.alias,
    builder: (column) => ColumnFilters(column),
  );
}

class $AliasSearchOrderingComposer
    extends Composer<_$AppDatabase, AliasSearch> {
  $AliasSearchOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get alias => $composableBuilder(
    column: $table.alias,
    builder: (column) => ColumnOrderings(column),
  );
}

class $AliasSearchAnnotationComposer
    extends Composer<_$AppDatabase, AliasSearch> {
  $AliasSearchAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get alias =>
      $composableBuilder(column: $table.alias, builder: (column) => column);
}

class $AliasSearchTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          AliasSearch,
          AliasSearchData,
          $AliasSearchFilterComposer,
          $AliasSearchOrderingComposer,
          $AliasSearchAnnotationComposer,
          $AliasSearchCreateCompanionBuilder,
          $AliasSearchUpdateCompanionBuilder,
          (
            AliasSearchData,
            BaseReferences<_$AppDatabase, AliasSearch, AliasSearchData>,
          ),
          AliasSearchData,
          PrefetchHooks Function()
        > {
  $AliasSearchTableManager(_$AppDatabase db, AliasSearch table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $AliasSearchFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $AliasSearchOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $AliasSearchAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String?> alias = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AliasSearchCompanion(alias: alias, rowid: rowid),
          createCompanionCallback:
              ({
                Value<String?> alias = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AliasSearchCompanion.insert(alias: alias, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<AliasSearch, AliasSearchData>(table),
                  BaseReferences<_$AppDatabase, AliasSearch, AliasSearchData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $AliasSearchProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      AliasSearch,
      AliasSearchData,
      $AliasSearchFilterComposer,
      $AliasSearchOrderingComposer,
      $AliasSearchAnnotationComposer,
      $AliasSearchCreateCompanionBuilder,
      $AliasSearchUpdateCompanionBuilder,
      (
        AliasSearchData,
        BaseReferences<_$AppDatabase, AliasSearch, AliasSearchData>,
      ),
      AliasSearchData,
      PrefetchHooks Function()
    >;
typedef $$WikiAliasesTableCreateCompanionBuilder =
    WikiAliasesCompanion Function({
      Value<int> id,
      required int entryId,
      required String alias,
      required String normalizedAlias,
      Value<bool> autoGenerated,
      required int createdAt,
    });
typedef $$WikiAliasesTableUpdateCompanionBuilder =
    WikiAliasesCompanion Function({
      Value<int> id,
      Value<int> entryId,
      Value<String> alias,
      Value<String> normalizedAlias,
      Value<bool> autoGenerated,
      Value<int> createdAt,
    });

final class $$WikiAliasesTableReferences
    extends BaseReferences<_$AppDatabase, $WikiAliasesTable, WikiAliasRow> {
  $$WikiAliasesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $WikiEntriesTable _entryIdTable(_$AppDatabase db) =>
      db.wikiEntries.createAlias('wiki_aliases__entry_id__wiki_entries__id');

  $$WikiEntriesTableProcessedTableManager get entryId {
    final $_column = $_itemColumn<int>('entry_id')!;

    final manager = $$WikiEntriesTableTableManager(
      $_db,
      $_db.wikiEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_entryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$WikiAliasesTableFilterComposer
    extends Composer<_$AppDatabase, $WikiAliasesTable> {
  $$WikiAliasesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get alias => $composableBuilder(
    column: $table.alias,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get normalizedAlias => $composableBuilder(
    column: $table.normalizedAlias,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get autoGenerated => $composableBuilder(
    column: $table.autoGenerated,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$WikiEntriesTableFilterComposer get entryId {
    final $$WikiEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableFilterComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiAliasesTableOrderingComposer
    extends Composer<_$AppDatabase, $WikiAliasesTable> {
  $$WikiAliasesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get alias => $composableBuilder(
    column: $table.alias,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get normalizedAlias => $composableBuilder(
    column: $table.normalizedAlias,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get autoGenerated => $composableBuilder(
    column: $table.autoGenerated,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$WikiEntriesTableOrderingComposer get entryId {
    final $$WikiEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiAliasesTableAnnotationComposer
    extends Composer<_$AppDatabase, $WikiAliasesTable> {
  $$WikiAliasesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get alias =>
      $composableBuilder(column: $table.alias, builder: (column) => column);

  GeneratedColumn<String> get normalizedAlias => $composableBuilder(
    column: $table.normalizedAlias,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get autoGenerated => $composableBuilder(
    column: $table.autoGenerated,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$WikiEntriesTableAnnotationComposer get entryId {
    final $$WikiEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiAliasesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WikiAliasesTable,
          WikiAliasRow,
          $$WikiAliasesTableFilterComposer,
          $$WikiAliasesTableOrderingComposer,
          $$WikiAliasesTableAnnotationComposer,
          $$WikiAliasesTableCreateCompanionBuilder,
          $$WikiAliasesTableUpdateCompanionBuilder,
          (WikiAliasRow, $$WikiAliasesTableReferences),
          WikiAliasRow,
          PrefetchHooks Function({bool entryId})
        > {
  $$WikiAliasesTableTableManager(_$AppDatabase db, $WikiAliasesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WikiAliasesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WikiAliasesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WikiAliasesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> entryId = const Value.absent(),
                Value<String> alias = const Value.absent(),
                Value<String> normalizedAlias = const Value.absent(),
                Value<bool> autoGenerated = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => WikiAliasesCompanion(
                id: id,
                entryId: entryId,
                alias: alias,
                normalizedAlias: normalizedAlias,
                autoGenerated: autoGenerated,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int entryId,
                required String alias,
                required String normalizedAlias,
                Value<bool> autoGenerated = const Value.absent(),
                required int createdAt,
              }) => WikiAliasesCompanion.insert(
                id: id,
                entryId: entryId,
                alias: alias,
                normalizedAlias: normalizedAlias,
                autoGenerated: autoGenerated,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WikiAliasesTable, WikiAliasRow>(table),
                  $$WikiAliasesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({entryId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (entryId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.entryId,
                                referencedTable: $$WikiAliasesTableReferences
                                    ._entryIdTable(db),
                                referencedColumn: $$WikiAliasesTableReferences
                                    ._entryIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$WikiAliasesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WikiAliasesTable,
      WikiAliasRow,
      $$WikiAliasesTableFilterComposer,
      $$WikiAliasesTableOrderingComposer,
      $$WikiAliasesTableAnnotationComposer,
      $$WikiAliasesTableCreateCompanionBuilder,
      $$WikiAliasesTableUpdateCompanionBuilder,
      (WikiAliasRow, $$WikiAliasesTableReferences),
      WikiAliasRow,
      PrefetchHooks Function({bool entryId})
    >;
typedef $$CorrectionsTableCreateCompanionBuilder =
    CorrectionsCompanion Function({
      Value<int> id,
      required String wrong,
      required String right,
      Value<int> hitCount,
      required int createdAt,
    });
typedef $$CorrectionsTableUpdateCompanionBuilder =
    CorrectionsCompanion Function({
      Value<int> id,
      Value<String> wrong,
      Value<String> right,
      Value<int> hitCount,
      Value<int> createdAt,
    });

class $$CorrectionsTableFilterComposer
    extends Composer<_$AppDatabase, $CorrectionsTable> {
  $$CorrectionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get wrong => $composableBuilder(
    column: $table.wrong,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get right => $composableBuilder(
    column: $table.right,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get hitCount => $composableBuilder(
    column: $table.hitCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CorrectionsTableOrderingComposer
    extends Composer<_$AppDatabase, $CorrectionsTable> {
  $$CorrectionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get wrong => $composableBuilder(
    column: $table.wrong,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get right => $composableBuilder(
    column: $table.right,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get hitCount => $composableBuilder(
    column: $table.hitCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CorrectionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CorrectionsTable> {
  $$CorrectionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get wrong =>
      $composableBuilder(column: $table.wrong, builder: (column) => column);

  GeneratedColumn<String> get right =>
      $composableBuilder(column: $table.right, builder: (column) => column);

  GeneratedColumn<int> get hitCount =>
      $composableBuilder(column: $table.hitCount, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$CorrectionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CorrectionsTable,
          CorrectionRow,
          $$CorrectionsTableFilterComposer,
          $$CorrectionsTableOrderingComposer,
          $$CorrectionsTableAnnotationComposer,
          $$CorrectionsTableCreateCompanionBuilder,
          $$CorrectionsTableUpdateCompanionBuilder,
          (
            CorrectionRow,
            BaseReferences<_$AppDatabase, $CorrectionsTable, CorrectionRow>,
          ),
          CorrectionRow,
          PrefetchHooks Function()
        > {
  $$CorrectionsTableTableManager(_$AppDatabase db, $CorrectionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CorrectionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CorrectionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CorrectionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> wrong = const Value.absent(),
                Value<String> right = const Value.absent(),
                Value<int> hitCount = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => CorrectionsCompanion(
                id: id,
                wrong: wrong,
                right: right,
                hitCount: hitCount,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String wrong,
                required String right,
                Value<int> hitCount = const Value.absent(),
                required int createdAt,
              }) => CorrectionsCompanion.insert(
                id: id,
                wrong: wrong,
                right: right,
                hitCount: hitCount,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CorrectionsTable, CorrectionRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $CorrectionsTable,
                    CorrectionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CorrectionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CorrectionsTable,
      CorrectionRow,
      $$CorrectionsTableFilterComposer,
      $$CorrectionsTableOrderingComposer,
      $$CorrectionsTableAnnotationComposer,
      $$CorrectionsTableCreateCompanionBuilder,
      $$CorrectionsTableUpdateCompanionBuilder,
      (
        CorrectionRow,
        BaseReferences<_$AppDatabase, $CorrectionsTable, CorrectionRow>,
      ),
      CorrectionRow,
      PrefetchHooks Function()
    >;
typedef $$ModelsTableCreateCompanionBuilder =
    ModelsCompanion Function({
      required String id,
      required ModelKind kind,
      required String displayName,
      required String relPath,
      required int expectedBytes,
      required String expectedSha256,
      Value<int?> minRamBytes,
      required ModelState state,
      Value<int?> downloadedAt,
      Value<int?> verifiedAt,
      Value<int?> sizeOnDisk,
      Value<int> rowid,
    });
typedef $$ModelsTableUpdateCompanionBuilder =
    ModelsCompanion Function({
      Value<String> id,
      Value<ModelKind> kind,
      Value<String> displayName,
      Value<String> relPath,
      Value<int> expectedBytes,
      Value<String> expectedSha256,
      Value<int?> minRamBytes,
      Value<ModelState> state,
      Value<int?> downloadedAt,
      Value<int?> verifiedAt,
      Value<int?> sizeOnDisk,
      Value<int> rowid,
    });

class $$ModelsTableFilterComposer
    extends Composer<_$AppDatabase, $ModelsTable> {
  $$ModelsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<ModelKind, ModelKind, String> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relPath => $composableBuilder(
    column: $table.relPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get expectedBytes => $composableBuilder(
    column: $table.expectedBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get expectedSha256 => $composableBuilder(
    column: $table.expectedSha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get minRamBytes => $composableBuilder(
    column: $table.minRamBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<ModelState, ModelState, String> get state =>
      $composableBuilder(
        column: $table.state,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<int> get downloadedAt => $composableBuilder(
    column: $table.downloadedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get verifiedAt => $composableBuilder(
    column: $table.verifiedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeOnDisk => $composableBuilder(
    column: $table.sizeOnDisk,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ModelsTableOrderingComposer
    extends Composer<_$AppDatabase, $ModelsTable> {
  $$ModelsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relPath => $composableBuilder(
    column: $table.relPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get expectedBytes => $composableBuilder(
    column: $table.expectedBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get expectedSha256 => $composableBuilder(
    column: $table.expectedSha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get minRamBytes => $composableBuilder(
    column: $table.minRamBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get downloadedAt => $composableBuilder(
    column: $table.downloadedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get verifiedAt => $composableBuilder(
    column: $table.verifiedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeOnDisk => $composableBuilder(
    column: $table.sizeOnDisk,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ModelsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ModelsTable> {
  $$ModelsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<ModelKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get relPath =>
      $composableBuilder(column: $table.relPath, builder: (column) => column);

  GeneratedColumn<int> get expectedBytes => $composableBuilder(
    column: $table.expectedBytes,
    builder: (column) => column,
  );

  GeneratedColumn<String> get expectedSha256 => $composableBuilder(
    column: $table.expectedSha256,
    builder: (column) => column,
  );

  GeneratedColumn<int> get minRamBytes => $composableBuilder(
    column: $table.minRamBytes,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<ModelState, String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get downloadedAt => $composableBuilder(
    column: $table.downloadedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get verifiedAt => $composableBuilder(
    column: $table.verifiedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sizeOnDisk => $composableBuilder(
    column: $table.sizeOnDisk,
    builder: (column) => column,
  );
}

class $$ModelsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ModelsTable,
          ModelRow,
          $$ModelsTableFilterComposer,
          $$ModelsTableOrderingComposer,
          $$ModelsTableAnnotationComposer,
          $$ModelsTableCreateCompanionBuilder,
          $$ModelsTableUpdateCompanionBuilder,
          (ModelRow, BaseReferences<_$AppDatabase, $ModelsTable, ModelRow>),
          ModelRow,
          PrefetchHooks Function()
        > {
  $$ModelsTableTableManager(_$AppDatabase db, $ModelsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ModelsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ModelsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ModelsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<ModelKind> kind = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<String> relPath = const Value.absent(),
                Value<int> expectedBytes = const Value.absent(),
                Value<String> expectedSha256 = const Value.absent(),
                Value<int?> minRamBytes = const Value.absent(),
                Value<ModelState> state = const Value.absent(),
                Value<int?> downloadedAt = const Value.absent(),
                Value<int?> verifiedAt = const Value.absent(),
                Value<int?> sizeOnDisk = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ModelsCompanion(
                id: id,
                kind: kind,
                displayName: displayName,
                relPath: relPath,
                expectedBytes: expectedBytes,
                expectedSha256: expectedSha256,
                minRamBytes: minRamBytes,
                state: state,
                downloadedAt: downloadedAt,
                verifiedAt: verifiedAt,
                sizeOnDisk: sizeOnDisk,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required ModelKind kind,
                required String displayName,
                required String relPath,
                required int expectedBytes,
                required String expectedSha256,
                Value<int?> minRamBytes = const Value.absent(),
                required ModelState state,
                Value<int?> downloadedAt = const Value.absent(),
                Value<int?> verifiedAt = const Value.absent(),
                Value<int?> sizeOnDisk = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ModelsCompanion.insert(
                id: id,
                kind: kind,
                displayName: displayName,
                relPath: relPath,
                expectedBytes: expectedBytes,
                expectedSha256: expectedSha256,
                minRamBytes: minRamBytes,
                state: state,
                downloadedAt: downloadedAt,
                verifiedAt: verifiedAt,
                sizeOnDisk: sizeOnDisk,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ModelsTable, ModelRow>(table),
                  BaseReferences<_$AppDatabase, $ModelsTable, ModelRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ModelsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ModelsTable,
      ModelRow,
      $$ModelsTableFilterComposer,
      $$ModelsTableOrderingComposer,
      $$ModelsTableAnnotationComposer,
      $$ModelsTableCreateCompanionBuilder,
      $$ModelsTableUpdateCompanionBuilder,
      (ModelRow, BaseReferences<_$AppDatabase, $ModelsTable, ModelRow>),
      ModelRow,
      PrefetchHooks Function()
    >;
typedef $$SettingsTableCreateCompanionBuilder =
    SettingsCompanion Function({
      required String key,
      required String value,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$SettingsTableUpdateCompanionBuilder =
    SettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$SettingsTableFilterComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SettingsTable> {
  $$SettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SettingsTable,
          SettingRow,
          $$SettingsTableFilterComposer,
          $$SettingsTableOrderingComposer,
          $$SettingsTableAnnotationComposer,
          $$SettingsTableCreateCompanionBuilder,
          $$SettingsTableUpdateCompanionBuilder,
          (
            SettingRow,
            BaseReferences<_$AppDatabase, $SettingsTable, SettingRow>,
          ),
          SettingRow,
          PrefetchHooks Function()
        > {
  $$SettingsTableTableManager(_$AppDatabase db, $SettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SettingsCompanion(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SettingsCompanion.insert(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SettingsTable, SettingRow>(table),
                  BaseReferences<_$AppDatabase, $SettingsTable, SettingRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SettingsTable,
      SettingRow,
      $$SettingsTableFilterComposer,
      $$SettingsTableOrderingComposer,
      $$SettingsTableAnnotationComposer,
      $$SettingsTableCreateCompanionBuilder,
      $$SettingsTableUpdateCompanionBuilder,
      (SettingRow, BaseReferences<_$AppDatabase, $SettingsTable, SettingRow>),
      SettingRow,
      PrefetchHooks Function()
    >;
typedef $$SpeakerSamplesTableCreateCompanionBuilder =
    SpeakerSamplesCompanion Function({
      Value<int> id,
      required int speakerId,
      required int recordingId,
      required int startMs,
      required int endMs,
      required Uint8List embedding,
      Value<String?> embeddingModelId,
      required int createdAt,
    });
typedef $$SpeakerSamplesTableUpdateCompanionBuilder =
    SpeakerSamplesCompanion Function({
      Value<int> id,
      Value<int> speakerId,
      Value<int> recordingId,
      Value<int> startMs,
      Value<int> endMs,
      Value<Uint8List> embedding,
      Value<String?> embeddingModelId,
      Value<int> createdAt,
    });

final class $$SpeakerSamplesTableReferences
    extends
        BaseReferences<_$AppDatabase, $SpeakerSamplesTable, SpeakerSampleRow> {
  $$SpeakerSamplesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $SpeakersTable _speakerIdTable(_$AppDatabase db) =>
      db.speakers.createAlias('speaker_samples__speaker_id__speakers__id');

  $$SpeakersTableProcessedTableManager get speakerId {
    final $_column = $_itemColumn<int>('speaker_id')!;

    final manager = $$SpeakersTableTableManager(
      $_db,
      $_db.speakers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_speakerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $RecordingsTable _recordingIdTable(_$AppDatabase db) => db.recordings
      .createAlias('speaker_samples__recording_id__recordings__id');

  $$RecordingsTableProcessedTableManager get recordingId {
    final $_column = $_itemColumn<int>('recording_id')!;

    final manager = $$RecordingsTableTableManager(
      $_db,
      $_db.recordings,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_recordingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$SpeakerSamplesTableFilterComposer
    extends Composer<_$AppDatabase, $SpeakerSamplesTable> {
  $$SpeakerSamplesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get embedding => $composableBuilder(
    column: $table.embedding,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get embeddingModelId => $composableBuilder(
    column: $table.embeddingModelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$SpeakersTableFilterComposer get speakerId {
    final $$SpeakersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableFilterComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableFilterComposer get recordingId {
    final $$RecordingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableFilterComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SpeakerSamplesTableOrderingComposer
    extends Composer<_$AppDatabase, $SpeakerSamplesTable> {
  $$SpeakerSamplesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get embedding => $composableBuilder(
    column: $table.embedding,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get embeddingModelId => $composableBuilder(
    column: $table.embeddingModelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$SpeakersTableOrderingComposer get speakerId {
    final $$SpeakersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableOrderingComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableOrderingComposer get recordingId {
    final $$RecordingsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableOrderingComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SpeakerSamplesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SpeakerSamplesTable> {
  $$SpeakerSamplesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  GeneratedColumn<Uint8List> get embedding =>
      $composableBuilder(column: $table.embedding, builder: (column) => column);

  GeneratedColumn<String> get embeddingModelId => $composableBuilder(
    column: $table.embeddingModelId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$SpeakersTableAnnotationComposer get speakerId {
    final $$SpeakersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableAnnotationComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableAnnotationComposer get recordingId {
    final $$RecordingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableAnnotationComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$SpeakerSamplesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SpeakerSamplesTable,
          SpeakerSampleRow,
          $$SpeakerSamplesTableFilterComposer,
          $$SpeakerSamplesTableOrderingComposer,
          $$SpeakerSamplesTableAnnotationComposer,
          $$SpeakerSamplesTableCreateCompanionBuilder,
          $$SpeakerSamplesTableUpdateCompanionBuilder,
          (SpeakerSampleRow, $$SpeakerSamplesTableReferences),
          SpeakerSampleRow,
          PrefetchHooks Function({bool speakerId, bool recordingId})
        > {
  $$SpeakerSamplesTableTableManager(
    _$AppDatabase db,
    $SpeakerSamplesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SpeakerSamplesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SpeakerSamplesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SpeakerSamplesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> speakerId = const Value.absent(),
                Value<int> recordingId = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<Uint8List> embedding = const Value.absent(),
                Value<String?> embeddingModelId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => SpeakerSamplesCompanion(
                id: id,
                speakerId: speakerId,
                recordingId: recordingId,
                startMs: startMs,
                endMs: endMs,
                embedding: embedding,
                embeddingModelId: embeddingModelId,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int speakerId,
                required int recordingId,
                required int startMs,
                required int endMs,
                required Uint8List embedding,
                Value<String?> embeddingModelId = const Value.absent(),
                required int createdAt,
              }) => SpeakerSamplesCompanion.insert(
                id: id,
                speakerId: speakerId,
                recordingId: recordingId,
                startMs: startMs,
                endMs: endMs,
                embedding: embedding,
                embeddingModelId: embeddingModelId,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SpeakerSamplesTable, SpeakerSampleRow>(table),
                  $$SpeakerSamplesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({speakerId = false, recordingId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (speakerId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.speakerId,
                                referencedTable: $$SpeakerSamplesTableReferences
                                    ._speakerIdTable(db),
                                referencedColumn:
                                    $$SpeakerSamplesTableReferences
                                        ._speakerIdTable(db)
                                        .id,
                              )
                              as T;
                    }
                    if (recordingId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.recordingId,
                                referencedTable: $$SpeakerSamplesTableReferences
                                    ._recordingIdTable(db),
                                referencedColumn:
                                    $$SpeakerSamplesTableReferences
                                        ._recordingIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$SpeakerSamplesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SpeakerSamplesTable,
      SpeakerSampleRow,
      $$SpeakerSamplesTableFilterComposer,
      $$SpeakerSamplesTableOrderingComposer,
      $$SpeakerSamplesTableAnnotationComposer,
      $$SpeakerSamplesTableCreateCompanionBuilder,
      $$SpeakerSamplesTableUpdateCompanionBuilder,
      (SpeakerSampleRow, $$SpeakerSamplesTableReferences),
      SpeakerSampleRow,
      PrefetchHooks Function({bool speakerId, bool recordingId})
    >;
typedef $$WikiLinksTableCreateCompanionBuilder =
    WikiLinksCompanion Function({
      Value<int> id,
      required int entryId,
      Value<int?> recordingId,
      Value<int?> segmentId,
      Value<int?> noteId,
      Value<double> relevance,
      Value<String> excerpt,
      required int occurredAt,
      required int createdAt,
    });
typedef $$WikiLinksTableUpdateCompanionBuilder =
    WikiLinksCompanion Function({
      Value<int> id,
      Value<int> entryId,
      Value<int?> recordingId,
      Value<int?> segmentId,
      Value<int?> noteId,
      Value<double> relevance,
      Value<String> excerpt,
      Value<int> occurredAt,
      Value<int> createdAt,
    });

final class $$WikiLinksTableReferences
    extends BaseReferences<_$AppDatabase, $WikiLinksTable, WikiLinkRow> {
  $$WikiLinksTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $WikiEntriesTable _entryIdTable(_$AppDatabase db) =>
      db.wikiEntries.createAlias('wiki_links__entry_id__wiki_entries__id');

  $$WikiEntriesTableProcessedTableManager get entryId {
    final $_column = $_itemColumn<int>('entry_id')!;

    final manager = $$WikiEntriesTableTableManager(
      $_db,
      $_db.wikiEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_entryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $RecordingsTable _recordingIdTable(_$AppDatabase db) =>
      db.recordings.createAlias('wiki_links__recording_id__recordings__id');

  $$RecordingsTableProcessedTableManager? get recordingId {
    final $_column = $_itemColumn<int>('recording_id');
    if ($_column == null) return null;
    final manager = $$RecordingsTableTableManager(
      $_db,
      $_db.recordings,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_recordingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $TranscriptSegmentsTable _segmentIdTable(_$AppDatabase db) => db
      .transcriptSegments
      .createAlias('wiki_links__segment_id__transcript_segments__id');

  $$TranscriptSegmentsTableProcessedTableManager? get segmentId {
    final $_column = $_itemColumn<int>('segment_id');
    if ($_column == null) return null;
    final manager = $$TranscriptSegmentsTableTableManager(
      $_db,
      $_db.transcriptSegments,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_segmentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $NotesTable _noteIdTable(_$AppDatabase db) =>
      db.notes.createAlias('wiki_links__note_id__notes__id');

  $$NotesTableProcessedTableManager? get noteId {
    final $_column = $_itemColumn<int>('note_id');
    if ($_column == null) return null;
    final manager = $$NotesTableTableManager(
      $_db,
      $_db.notes,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_noteIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$WikiLinksTableFilterComposer
    extends Composer<_$AppDatabase, $WikiLinksTable> {
  $$WikiLinksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get relevance => $composableBuilder(
    column: $table.relevance,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$WikiEntriesTableFilterComposer get entryId {
    final $$WikiEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableFilterComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableFilterComposer get recordingId {
    final $$RecordingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableFilterComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TranscriptSegmentsTableFilterComposer get segmentId {
    final $$TranscriptSegmentsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.segmentId,
      referencedTable: $db.transcriptSegments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TranscriptSegmentsTableFilterComposer(
            $db: $db,
            $table: $db.transcriptSegments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$NotesTableFilterComposer get noteId {
    final $$NotesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.noteId,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableFilterComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiLinksTableOrderingComposer
    extends Composer<_$AppDatabase, $WikiLinksTable> {
  $$WikiLinksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get relevance => $composableBuilder(
    column: $table.relevance,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$WikiEntriesTableOrderingComposer get entryId {
    final $$WikiEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableOrderingComposer get recordingId {
    final $$RecordingsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableOrderingComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TranscriptSegmentsTableOrderingComposer get segmentId {
    final $$TranscriptSegmentsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.segmentId,
      referencedTable: $db.transcriptSegments,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TranscriptSegmentsTableOrderingComposer(
            $db: $db,
            $table: $db.transcriptSegments,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$NotesTableOrderingComposer get noteId {
    final $$NotesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.noteId,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableOrderingComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiLinksTableAnnotationComposer
    extends Composer<_$AppDatabase, $WikiLinksTable> {
  $$WikiLinksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<double> get relevance =>
      $composableBuilder(column: $table.relevance, builder: (column) => column);

  GeneratedColumn<String> get excerpt =>
      $composableBuilder(column: $table.excerpt, builder: (column) => column);

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$WikiEntriesTableAnnotationComposer get entryId {
    final $$WikiEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableAnnotationComposer get recordingId {
    final $$RecordingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableAnnotationComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TranscriptSegmentsTableAnnotationComposer get segmentId {
    final $$TranscriptSegmentsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.segmentId,
          referencedTable: $db.transcriptSegments,
          getReferencedColumn: (t) => t.id,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$TranscriptSegmentsTableAnnotationComposer(
                $db: $db,
                $table: $db.transcriptSegments,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return composer;
  }

  $$NotesTableAnnotationComposer get noteId {
    final $$NotesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.noteId,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableAnnotationComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiLinksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WikiLinksTable,
          WikiLinkRow,
          $$WikiLinksTableFilterComposer,
          $$WikiLinksTableOrderingComposer,
          $$WikiLinksTableAnnotationComposer,
          $$WikiLinksTableCreateCompanionBuilder,
          $$WikiLinksTableUpdateCompanionBuilder,
          (WikiLinkRow, $$WikiLinksTableReferences),
          WikiLinkRow,
          PrefetchHooks Function({
            bool entryId,
            bool recordingId,
            bool segmentId,
            bool noteId,
          })
        > {
  $$WikiLinksTableTableManager(_$AppDatabase db, $WikiLinksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WikiLinksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WikiLinksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WikiLinksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> entryId = const Value.absent(),
                Value<int?> recordingId = const Value.absent(),
                Value<int?> segmentId = const Value.absent(),
                Value<int?> noteId = const Value.absent(),
                Value<double> relevance = const Value.absent(),
                Value<String> excerpt = const Value.absent(),
                Value<int> occurredAt = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => WikiLinksCompanion(
                id: id,
                entryId: entryId,
                recordingId: recordingId,
                segmentId: segmentId,
                noteId: noteId,
                relevance: relevance,
                excerpt: excerpt,
                occurredAt: occurredAt,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int entryId,
                Value<int?> recordingId = const Value.absent(),
                Value<int?> segmentId = const Value.absent(),
                Value<int?> noteId = const Value.absent(),
                Value<double> relevance = const Value.absent(),
                Value<String> excerpt = const Value.absent(),
                required int occurredAt,
                required int createdAt,
              }) => WikiLinksCompanion.insert(
                id: id,
                entryId: entryId,
                recordingId: recordingId,
                segmentId: segmentId,
                noteId: noteId,
                relevance: relevance,
                excerpt: excerpt,
                occurredAt: occurredAt,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WikiLinksTable, WikiLinkRow>(table),
                  $$WikiLinksTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                entryId = false,
                recordingId = false,
                segmentId = false,
                noteId = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (entryId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.entryId,
                                    referencedTable: $$WikiLinksTableReferences
                                        ._entryIdTable(db),
                                    referencedColumn: $$WikiLinksTableReferences
                                        ._entryIdTable(db)
                                        .id,
                                  )
                                  as T;
                        }
                        if (recordingId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.recordingId,
                                    referencedTable: $$WikiLinksTableReferences
                                        ._recordingIdTable(db),
                                    referencedColumn: $$WikiLinksTableReferences
                                        ._recordingIdTable(db)
                                        .id,
                                  )
                                  as T;
                        }
                        if (segmentId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.segmentId,
                                    referencedTable: $$WikiLinksTableReferences
                                        ._segmentIdTable(db),
                                    referencedColumn: $$WikiLinksTableReferences
                                        ._segmentIdTable(db)
                                        .id,
                                  )
                                  as T;
                        }
                        if (noteId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.noteId,
                                    referencedTable: $$WikiLinksTableReferences
                                        ._noteIdTable(db),
                                    referencedColumn: $$WikiLinksTableReferences
                                        ._noteIdTable(db)
                                        .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$WikiLinksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WikiLinksTable,
      WikiLinkRow,
      $$WikiLinksTableFilterComposer,
      $$WikiLinksTableOrderingComposer,
      $$WikiLinksTableAnnotationComposer,
      $$WikiLinksTableCreateCompanionBuilder,
      $$WikiLinksTableUpdateCompanionBuilder,
      (WikiLinkRow, $$WikiLinksTableReferences),
      WikiLinkRow,
      PrefetchHooks Function({
        bool entryId,
        bool recordingId,
        bool segmentId,
        bool noteId,
      })
    >;
typedef $$WikiSuggestionsTableCreateCompanionBuilder =
    WikiSuggestionsCompanion Function({
      Value<int> id,
      required WikiSuggestionKind kind,
      required int targetEntryId,
      Value<int?> sourceEntryId,
      required String candidateName,
      required String normalizedCandidate,
      required double score,
      Value<int?> speakerId,
      Value<int?> evidenceRecordingId,
      Value<String?> excerpt,
      required WikiSuggestionStatus status,
      required int createdAt,
      Value<int?> resolvedAt,
    });
typedef $$WikiSuggestionsTableUpdateCompanionBuilder =
    WikiSuggestionsCompanion Function({
      Value<int> id,
      Value<WikiSuggestionKind> kind,
      Value<int> targetEntryId,
      Value<int?> sourceEntryId,
      Value<String> candidateName,
      Value<String> normalizedCandidate,
      Value<double> score,
      Value<int?> speakerId,
      Value<int?> evidenceRecordingId,
      Value<String?> excerpt,
      Value<WikiSuggestionStatus> status,
      Value<int> createdAt,
      Value<int?> resolvedAt,
    });

final class $$WikiSuggestionsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $WikiSuggestionsTable,
          WikiSuggestionRow
        > {
  $$WikiSuggestionsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $WikiEntriesTable _targetEntryIdTable(_$AppDatabase db) => db
      .wikiEntries
      .createAlias('wiki_suggestions__target_entry_id__wiki_entries__id');

  $$WikiEntriesTableProcessedTableManager get targetEntryId {
    final $_column = $_itemColumn<int>('target_entry_id')!;

    final manager = $$WikiEntriesTableTableManager(
      $_db,
      $_db.wikiEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_targetEntryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $WikiEntriesTable _sourceEntryIdTable(_$AppDatabase db) => db
      .wikiEntries
      .createAlias('wiki_suggestions__source_entry_id__wiki_entries__id');

  $$WikiEntriesTableProcessedTableManager? get sourceEntryId {
    final $_column = $_itemColumn<int>('source_entry_id');
    if ($_column == null) return null;
    final manager = $$WikiEntriesTableTableManager(
      $_db,
      $_db.wikiEntries,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sourceEntryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $SpeakersTable _speakerIdTable(_$AppDatabase db) =>
      db.speakers.createAlias('wiki_suggestions__speaker_id__speakers__id');

  $$SpeakersTableProcessedTableManager? get speakerId {
    final $_column = $_itemColumn<int>('speaker_id');
    if ($_column == null) return null;
    final manager = $$SpeakersTableTableManager(
      $_db,
      $_db.speakers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_speakerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $RecordingsTable _evidenceRecordingIdTable(_$AppDatabase db) => db
      .recordings
      .createAlias('wiki_suggestions__evidence_recording_id__recordings__id');

  $$RecordingsTableProcessedTableManager? get evidenceRecordingId {
    final $_column = $_itemColumn<int>('evidence_recording_id');
    if ($_column == null) return null;
    final manager = $$RecordingsTableTableManager(
      $_db,
      $_db.recordings,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_evidenceRecordingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$WikiSuggestionsTableFilterComposer
    extends Composer<_$AppDatabase, $WikiSuggestionsTable> {
  $$WikiSuggestionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<WikiSuggestionKind, WikiSuggestionKind, String>
  get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get candidateName => $composableBuilder(
    column: $table.candidateName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get normalizedCandidate => $composableBuilder(
    column: $table.normalizedCandidate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get score => $composableBuilder(
    column: $table.score,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<
    WikiSuggestionStatus,
    WikiSuggestionStatus,
    String
  >
  get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get resolvedAt => $composableBuilder(
    column: $table.resolvedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$WikiEntriesTableFilterComposer get targetEntryId {
    final $$WikiEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetEntryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableFilterComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$WikiEntriesTableFilterComposer get sourceEntryId {
    final $$WikiEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceEntryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableFilterComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SpeakersTableFilterComposer get speakerId {
    final $$SpeakersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableFilterComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableFilterComposer get evidenceRecordingId {
    final $$RecordingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.evidenceRecordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableFilterComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiSuggestionsTableOrderingComposer
    extends Composer<_$AppDatabase, $WikiSuggestionsTable> {
  $$WikiSuggestionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get candidateName => $composableBuilder(
    column: $table.candidateName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get normalizedCandidate => $composableBuilder(
    column: $table.normalizedCandidate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get score => $composableBuilder(
    column: $table.score,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get excerpt => $composableBuilder(
    column: $table.excerpt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get resolvedAt => $composableBuilder(
    column: $table.resolvedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$WikiEntriesTableOrderingComposer get targetEntryId {
    final $$WikiEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetEntryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$WikiEntriesTableOrderingComposer get sourceEntryId {
    final $$WikiEntriesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceEntryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableOrderingComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SpeakersTableOrderingComposer get speakerId {
    final $$SpeakersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableOrderingComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableOrderingComposer get evidenceRecordingId {
    final $$RecordingsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.evidenceRecordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableOrderingComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiSuggestionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $WikiSuggestionsTable> {
  $$WikiSuggestionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<WikiSuggestionKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get candidateName => $composableBuilder(
    column: $table.candidateName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get normalizedCandidate => $composableBuilder(
    column: $table.normalizedCandidate,
    builder: (column) => column,
  );

  GeneratedColumn<double> get score =>
      $composableBuilder(column: $table.score, builder: (column) => column);

  GeneratedColumn<String> get excerpt =>
      $composableBuilder(column: $table.excerpt, builder: (column) => column);

  GeneratedColumnWithTypeConverter<WikiSuggestionStatus, String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get resolvedAt => $composableBuilder(
    column: $table.resolvedAt,
    builder: (column) => column,
  );

  $$WikiEntriesTableAnnotationComposer get targetEntryId {
    final $$WikiEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetEntryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$WikiEntriesTableAnnotationComposer get sourceEntryId {
    final $$WikiEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceEntryId,
      referencedTable: $db.wikiEntries,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$WikiEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.wikiEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$SpeakersTableAnnotationComposer get speakerId {
    final $$SpeakersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.speakerId,
      referencedTable: $db.speakers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SpeakersTableAnnotationComposer(
            $db: $db,
            $table: $db.speakers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$RecordingsTableAnnotationComposer get evidenceRecordingId {
    final $$RecordingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.evidenceRecordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableAnnotationComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$WikiSuggestionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WikiSuggestionsTable,
          WikiSuggestionRow,
          $$WikiSuggestionsTableFilterComposer,
          $$WikiSuggestionsTableOrderingComposer,
          $$WikiSuggestionsTableAnnotationComposer,
          $$WikiSuggestionsTableCreateCompanionBuilder,
          $$WikiSuggestionsTableUpdateCompanionBuilder,
          (WikiSuggestionRow, $$WikiSuggestionsTableReferences),
          WikiSuggestionRow,
          PrefetchHooks Function({
            bool targetEntryId,
            bool sourceEntryId,
            bool speakerId,
            bool evidenceRecordingId,
          })
        > {
  $$WikiSuggestionsTableTableManager(
    _$AppDatabase db,
    $WikiSuggestionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WikiSuggestionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WikiSuggestionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WikiSuggestionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<WikiSuggestionKind> kind = const Value.absent(),
                Value<int> targetEntryId = const Value.absent(),
                Value<int?> sourceEntryId = const Value.absent(),
                Value<String> candidateName = const Value.absent(),
                Value<String> normalizedCandidate = const Value.absent(),
                Value<double> score = const Value.absent(),
                Value<int?> speakerId = const Value.absent(),
                Value<int?> evidenceRecordingId = const Value.absent(),
                Value<String?> excerpt = const Value.absent(),
                Value<WikiSuggestionStatus> status = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> resolvedAt = const Value.absent(),
              }) => WikiSuggestionsCompanion(
                id: id,
                kind: kind,
                targetEntryId: targetEntryId,
                sourceEntryId: sourceEntryId,
                candidateName: candidateName,
                normalizedCandidate: normalizedCandidate,
                score: score,
                speakerId: speakerId,
                evidenceRecordingId: evidenceRecordingId,
                excerpt: excerpt,
                status: status,
                createdAt: createdAt,
                resolvedAt: resolvedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required WikiSuggestionKind kind,
                required int targetEntryId,
                Value<int?> sourceEntryId = const Value.absent(),
                required String candidateName,
                required String normalizedCandidate,
                required double score,
                Value<int?> speakerId = const Value.absent(),
                Value<int?> evidenceRecordingId = const Value.absent(),
                Value<String?> excerpt = const Value.absent(),
                required WikiSuggestionStatus status,
                required int createdAt,
                Value<int?> resolvedAt = const Value.absent(),
              }) => WikiSuggestionsCompanion.insert(
                id: id,
                kind: kind,
                targetEntryId: targetEntryId,
                sourceEntryId: sourceEntryId,
                candidateName: candidateName,
                normalizedCandidate: normalizedCandidate,
                score: score,
                speakerId: speakerId,
                evidenceRecordingId: evidenceRecordingId,
                excerpt: excerpt,
                status: status,
                createdAt: createdAt,
                resolvedAt: resolvedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WikiSuggestionsTable, WikiSuggestionRow>(table),
                  $$WikiSuggestionsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                targetEntryId = false,
                sourceEntryId = false,
                speakerId = false,
                evidenceRecordingId = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (targetEntryId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.targetEntryId,
                                    referencedTable:
                                        $$WikiSuggestionsTableReferences
                                            ._targetEntryIdTable(db),
                                    referencedColumn:
                                        $$WikiSuggestionsTableReferences
                                            ._targetEntryIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }
                        if (sourceEntryId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.sourceEntryId,
                                    referencedTable:
                                        $$WikiSuggestionsTableReferences
                                            ._sourceEntryIdTable(db),
                                    referencedColumn:
                                        $$WikiSuggestionsTableReferences
                                            ._sourceEntryIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }
                        if (speakerId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.speakerId,
                                    referencedTable:
                                        $$WikiSuggestionsTableReferences
                                            ._speakerIdTable(db),
                                    referencedColumn:
                                        $$WikiSuggestionsTableReferences
                                            ._speakerIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }
                        if (evidenceRecordingId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.evidenceRecordingId,
                                    referencedTable:
                                        $$WikiSuggestionsTableReferences
                                            ._evidenceRecordingIdTable(db),
                                    referencedColumn:
                                        $$WikiSuggestionsTableReferences
                                            ._evidenceRecordingIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$WikiSuggestionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WikiSuggestionsTable,
      WikiSuggestionRow,
      $$WikiSuggestionsTableFilterComposer,
      $$WikiSuggestionsTableOrderingComposer,
      $$WikiSuggestionsTableAnnotationComposer,
      $$WikiSuggestionsTableCreateCompanionBuilder,
      $$WikiSuggestionsTableUpdateCompanionBuilder,
      (WikiSuggestionRow, $$WikiSuggestionsTableReferences),
      WikiSuggestionRow,
      PrefetchHooks Function({
        bool targetEntryId,
        bool sourceEntryId,
        bool speakerId,
        bool evidenceRecordingId,
      })
    >;
typedef $$AskThreadsTableCreateCompanionBuilder =
    AskThreadsCompanion Function({
      Value<int> id,
      required String title,
      required int createdAt,
      required int updatedAt,
    });
typedef $$AskThreadsTableUpdateCompanionBuilder =
    AskThreadsCompanion Function({
      Value<int> id,
      Value<String> title,
      Value<int> createdAt,
      Value<int> updatedAt,
    });

final class $$AskThreadsTableReferences
    extends BaseReferences<_$AppDatabase, $AskThreadsTable, AskThreadRow> {
  $$AskThreadsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$AskTurnsTable, List<AskTurnRow>>
  _askTurnsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.askTurns,
    aliasName: 'ask_threads__id__ask_turns__thread_id',
  );

  $$AskTurnsTableProcessedTableManager get askTurnsRefs {
    final manager = $$AskTurnsTableTableManager(
      $_db,
      $_db.askTurns,
    ).filter((f) => f.threadId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_askTurnsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$AskThreadsTableFilterComposer
    extends Composer<_$AppDatabase, $AskThreadsTable> {
  $$AskThreadsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> askTurnsRefs(
    Expression<bool> Function($$AskTurnsTableFilterComposer f) f,
  ) {
    final $$AskTurnsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.askTurns,
      getReferencedColumn: (t) => t.threadId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AskTurnsTableFilterComposer(
            $db: $db,
            $table: $db.askTurns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$AskThreadsTableOrderingComposer
    extends Composer<_$AppDatabase, $AskThreadsTable> {
  $$AskThreadsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AskThreadsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AskThreadsTable> {
  $$AskThreadsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  Expression<T> askTurnsRefs<T extends Object>(
    Expression<T> Function($$AskTurnsTableAnnotationComposer a) f,
  ) {
    final $$AskTurnsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.askTurns,
      getReferencedColumn: (t) => t.threadId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AskTurnsTableAnnotationComposer(
            $db: $db,
            $table: $db.askTurns,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$AskThreadsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AskThreadsTable,
          AskThreadRow,
          $$AskThreadsTableFilterComposer,
          $$AskThreadsTableOrderingComposer,
          $$AskThreadsTableAnnotationComposer,
          $$AskThreadsTableCreateCompanionBuilder,
          $$AskThreadsTableUpdateCompanionBuilder,
          (AskThreadRow, $$AskThreadsTableReferences),
          AskThreadRow,
          PrefetchHooks Function({bool askTurnsRefs})
        > {
  $$AskThreadsTableTableManager(_$AppDatabase db, $AskThreadsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AskThreadsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AskThreadsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AskThreadsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
              }) => AskThreadsCompanion(
                id: id,
                title: title,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String title,
                required int createdAt,
                required int updatedAt,
              }) => AskThreadsCompanion.insert(
                id: id,
                title: title,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AskThreadsTable, AskThreadRow>(table),
                  $$AskThreadsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({askTurnsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (askTurnsRefs) db.askTurns],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (askTurnsRefs)
                    await $_getPrefetchedDataByColumns<
                      AskThreadRow,
                      $AskThreadsTable,
                      AskTurnRow,
                      $AskTurnsTable
                    >(
                      currentTable: table,
                      referencedTable: $$AskThreadsTableReferences
                          ._askTurnsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$AskThreadsTableReferences(
                            db,
                            table,
                            p0,
                          ).askTurnsRefs,
                      currentColumn: 'id',
                      referencedColumn: 'thread_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$AskThreadsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AskThreadsTable,
      AskThreadRow,
      $$AskThreadsTableFilterComposer,
      $$AskThreadsTableOrderingComposer,
      $$AskThreadsTableAnnotationComposer,
      $$AskThreadsTableCreateCompanionBuilder,
      $$AskThreadsTableUpdateCompanionBuilder,
      (AskThreadRow, $$AskThreadsTableReferences),
      AskThreadRow,
      PrefetchHooks Function({bool askTurnsRefs})
    >;
typedef $$AskTurnsTableCreateCompanionBuilder =
    AskTurnsCompanion Function({
      Value<int> id,
      required int threadId,
      required int position,
      required String question,
      required String answer,
      required String provenance,
      required bool offDevice,
      Value<String?> notice,
      required String trailJson,
      required int createdAt,
    });
typedef $$AskTurnsTableUpdateCompanionBuilder =
    AskTurnsCompanion Function({
      Value<int> id,
      Value<int> threadId,
      Value<int> position,
      Value<String> question,
      Value<String> answer,
      Value<String> provenance,
      Value<bool> offDevice,
      Value<String?> notice,
      Value<String> trailJson,
      Value<int> createdAt,
    });

final class $$AskTurnsTableReferences
    extends BaseReferences<_$AppDatabase, $AskTurnsTable, AskTurnRow> {
  $$AskTurnsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $AskThreadsTable _threadIdTable(_$AppDatabase db) =>
      db.askThreads.createAlias('ask_turns__thread_id__ask_threads__id');

  $$AskThreadsTableProcessedTableManager get threadId {
    final $_column = $_itemColumn<int>('thread_id')!;

    final manager = $$AskThreadsTableTableManager(
      $_db,
      $_db.askThreads,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_threadIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AskTurnsTableFilterComposer
    extends Composer<_$AppDatabase, $AskTurnsTable> {
  $$AskTurnsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get question => $composableBuilder(
    column: $table.question,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get answer => $composableBuilder(
    column: $table.answer,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get provenance => $composableBuilder(
    column: $table.provenance,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get offDevice => $composableBuilder(
    column: $table.offDevice,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notice => $composableBuilder(
    column: $table.notice,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get trailJson => $composableBuilder(
    column: $table.trailJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$AskThreadsTableFilterComposer get threadId {
    final $$AskThreadsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.threadId,
      referencedTable: $db.askThreads,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AskThreadsTableFilterComposer(
            $db: $db,
            $table: $db.askThreads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AskTurnsTableOrderingComposer
    extends Composer<_$AppDatabase, $AskTurnsTable> {
  $$AskTurnsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get question => $composableBuilder(
    column: $table.question,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get answer => $composableBuilder(
    column: $table.answer,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get provenance => $composableBuilder(
    column: $table.provenance,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get offDevice => $composableBuilder(
    column: $table.offDevice,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notice => $composableBuilder(
    column: $table.notice,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get trailJson => $composableBuilder(
    column: $table.trailJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$AskThreadsTableOrderingComposer get threadId {
    final $$AskThreadsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.threadId,
      referencedTable: $db.askThreads,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AskThreadsTableOrderingComposer(
            $db: $db,
            $table: $db.askThreads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AskTurnsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AskTurnsTable> {
  $$AskTurnsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get question =>
      $composableBuilder(column: $table.question, builder: (column) => column);

  GeneratedColumn<String> get answer =>
      $composableBuilder(column: $table.answer, builder: (column) => column);

  GeneratedColumn<String> get provenance => $composableBuilder(
    column: $table.provenance,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get offDevice =>
      $composableBuilder(column: $table.offDevice, builder: (column) => column);

  GeneratedColumn<String> get notice =>
      $composableBuilder(column: $table.notice, builder: (column) => column);

  GeneratedColumn<String> get trailJson =>
      $composableBuilder(column: $table.trailJson, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$AskThreadsTableAnnotationComposer get threadId {
    final $$AskThreadsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.threadId,
      referencedTable: $db.askThreads,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AskThreadsTableAnnotationComposer(
            $db: $db,
            $table: $db.askThreads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AskTurnsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AskTurnsTable,
          AskTurnRow,
          $$AskTurnsTableFilterComposer,
          $$AskTurnsTableOrderingComposer,
          $$AskTurnsTableAnnotationComposer,
          $$AskTurnsTableCreateCompanionBuilder,
          $$AskTurnsTableUpdateCompanionBuilder,
          (AskTurnRow, $$AskTurnsTableReferences),
          AskTurnRow,
          PrefetchHooks Function({bool threadId})
        > {
  $$AskTurnsTableTableManager(_$AppDatabase db, $AskTurnsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AskTurnsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AskTurnsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AskTurnsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> threadId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String> question = const Value.absent(),
                Value<String> answer = const Value.absent(),
                Value<String> provenance = const Value.absent(),
                Value<bool> offDevice = const Value.absent(),
                Value<String?> notice = const Value.absent(),
                Value<String> trailJson = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => AskTurnsCompanion(
                id: id,
                threadId: threadId,
                position: position,
                question: question,
                answer: answer,
                provenance: provenance,
                offDevice: offDevice,
                notice: notice,
                trailJson: trailJson,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int threadId,
                required int position,
                required String question,
                required String answer,
                required String provenance,
                required bool offDevice,
                Value<String?> notice = const Value.absent(),
                required String trailJson,
                required int createdAt,
              }) => AskTurnsCompanion.insert(
                id: id,
                threadId: threadId,
                position: position,
                question: question,
                answer: answer,
                provenance: provenance,
                offDevice: offDevice,
                notice: notice,
                trailJson: trailJson,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AskTurnsTable, AskTurnRow>(table),
                  $$AskTurnsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({threadId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (threadId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.threadId,
                                referencedTable: $$AskTurnsTableReferences
                                    ._threadIdTable(db),
                                referencedColumn: $$AskTurnsTableReferences
                                    ._threadIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AskTurnsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AskTurnsTable,
      AskTurnRow,
      $$AskTurnsTableFilterComposer,
      $$AskTurnsTableOrderingComposer,
      $$AskTurnsTableAnnotationComposer,
      $$AskTurnsTableCreateCompanionBuilder,
      $$AskTurnsTableUpdateCompanionBuilder,
      (AskTurnRow, $$AskTurnsTableReferences),
      AskTurnRow,
      PrefetchHooks Function({bool threadId})
    >;
typedef $$PassageEmbeddingsTableCreateCompanionBuilder =
    PassageEmbeddingsCompanion Function({
      Value<int> id,
      required int recordingId,
      Value<int?> noteId,
      Value<int?> segmentFrom,
      Value<int?> segmentTo,
      Value<int> startMs,
      Value<int> endMs,
      required Uint8List vector,
      required int dim,
      required String modelId,
      required int createdAt,
    });
typedef $$PassageEmbeddingsTableUpdateCompanionBuilder =
    PassageEmbeddingsCompanion Function({
      Value<int> id,
      Value<int> recordingId,
      Value<int?> noteId,
      Value<int?> segmentFrom,
      Value<int?> segmentTo,
      Value<int> startMs,
      Value<int> endMs,
      Value<Uint8List> vector,
      Value<int> dim,
      Value<String> modelId,
      Value<int> createdAt,
    });

final class $$PassageEmbeddingsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $PassageEmbeddingsTable,
          PassageEmbeddingRow
        > {
  $$PassageEmbeddingsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $RecordingsTable _recordingIdTable(_$AppDatabase db) => db.recordings
      .createAlias('passage_embeddings__recording_id__recordings__id');

  $$RecordingsTableProcessedTableManager get recordingId {
    final $_column = $_itemColumn<int>('recording_id')!;

    final manager = $$RecordingsTableTableManager(
      $_db,
      $_db.recordings,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_recordingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $NotesTable _noteIdTable(_$AppDatabase db) =>
      db.notes.createAlias('passage_embeddings__note_id__notes__id');

  $$NotesTableProcessedTableManager? get noteId {
    final $_column = $_itemColumn<int>('note_id');
    if ($_column == null) return null;
    final manager = $$NotesTableTableManager(
      $_db,
      $_db.notes,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_noteIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PassageEmbeddingsTableFilterComposer
    extends Composer<_$AppDatabase, $PassageEmbeddingsTable> {
  $$PassageEmbeddingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get segmentFrom => $composableBuilder(
    column: $table.segmentFrom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get segmentTo => $composableBuilder(
    column: $table.segmentTo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get vector => $composableBuilder(
    column: $table.vector,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get dim => $composableBuilder(
    column: $table.dim,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$RecordingsTableFilterComposer get recordingId {
    final $$RecordingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableFilterComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$NotesTableFilterComposer get noteId {
    final $$NotesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.noteId,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableFilterComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PassageEmbeddingsTableOrderingComposer
    extends Composer<_$AppDatabase, $PassageEmbeddingsTable> {
  $$PassageEmbeddingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get segmentFrom => $composableBuilder(
    column: $table.segmentFrom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get segmentTo => $composableBuilder(
    column: $table.segmentTo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get vector => $composableBuilder(
    column: $table.vector,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get dim => $composableBuilder(
    column: $table.dim,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$RecordingsTableOrderingComposer get recordingId {
    final $$RecordingsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableOrderingComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$NotesTableOrderingComposer get noteId {
    final $$NotesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.noteId,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableOrderingComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PassageEmbeddingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PassageEmbeddingsTable> {
  $$PassageEmbeddingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get segmentFrom => $composableBuilder(
    column: $table.segmentFrom,
    builder: (column) => column,
  );

  GeneratedColumn<int> get segmentTo =>
      $composableBuilder(column: $table.segmentTo, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  GeneratedColumn<Uint8List> get vector =>
      $composableBuilder(column: $table.vector, builder: (column) => column);

  GeneratedColumn<int> get dim =>
      $composableBuilder(column: $table.dim, builder: (column) => column);

  GeneratedColumn<String> get modelId =>
      $composableBuilder(column: $table.modelId, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$RecordingsTableAnnotationComposer get recordingId {
    final $$RecordingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableAnnotationComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$NotesTableAnnotationComposer get noteId {
    final $$NotesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.noteId,
      referencedTable: $db.notes,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$NotesTableAnnotationComposer(
            $db: $db,
            $table: $db.notes,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PassageEmbeddingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PassageEmbeddingsTable,
          PassageEmbeddingRow,
          $$PassageEmbeddingsTableFilterComposer,
          $$PassageEmbeddingsTableOrderingComposer,
          $$PassageEmbeddingsTableAnnotationComposer,
          $$PassageEmbeddingsTableCreateCompanionBuilder,
          $$PassageEmbeddingsTableUpdateCompanionBuilder,
          (PassageEmbeddingRow, $$PassageEmbeddingsTableReferences),
          PassageEmbeddingRow,
          PrefetchHooks Function({bool recordingId, bool noteId})
        > {
  $$PassageEmbeddingsTableTableManager(
    _$AppDatabase db,
    $PassageEmbeddingsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PassageEmbeddingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PassageEmbeddingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PassageEmbeddingsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> recordingId = const Value.absent(),
                Value<int?> noteId = const Value.absent(),
                Value<int?> segmentFrom = const Value.absent(),
                Value<int?> segmentTo = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<Uint8List> vector = const Value.absent(),
                Value<int> dim = const Value.absent(),
                Value<String> modelId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
              }) => PassageEmbeddingsCompanion(
                id: id,
                recordingId: recordingId,
                noteId: noteId,
                segmentFrom: segmentFrom,
                segmentTo: segmentTo,
                startMs: startMs,
                endMs: endMs,
                vector: vector,
                dim: dim,
                modelId: modelId,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int recordingId,
                Value<int?> noteId = const Value.absent(),
                Value<int?> segmentFrom = const Value.absent(),
                Value<int?> segmentTo = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                required Uint8List vector,
                required int dim,
                required String modelId,
                required int createdAt,
              }) => PassageEmbeddingsCompanion.insert(
                id: id,
                recordingId: recordingId,
                noteId: noteId,
                segmentFrom: segmentFrom,
                segmentTo: segmentTo,
                startMs: startMs,
                endMs: endMs,
                vector: vector,
                dim: dim,
                modelId: modelId,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PassageEmbeddingsTable, PassageEmbeddingRow>(
                    table,
                  ),
                  $$PassageEmbeddingsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({recordingId = false, noteId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (recordingId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.recordingId,
                                referencedTable:
                                    $$PassageEmbeddingsTableReferences
                                        ._recordingIdTable(db),
                                referencedColumn:
                                    $$PassageEmbeddingsTableReferences
                                        ._recordingIdTable(db)
                                        .id,
                              )
                              as T;
                    }
                    if (noteId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.noteId,
                                referencedTable:
                                    $$PassageEmbeddingsTableReferences
                                        ._noteIdTable(db),
                                referencedColumn:
                                    $$PassageEmbeddingsTableReferences
                                        ._noteIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PassageEmbeddingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PassageEmbeddingsTable,
      PassageEmbeddingRow,
      $$PassageEmbeddingsTableFilterComposer,
      $$PassageEmbeddingsTableOrderingComposer,
      $$PassageEmbeddingsTableAnnotationComposer,
      $$PassageEmbeddingsTableCreateCompanionBuilder,
      $$PassageEmbeddingsTableUpdateCompanionBuilder,
      (PassageEmbeddingRow, $$PassageEmbeddingsTableReferences),
      PassageEmbeddingRow,
      PrefetchHooks Function({bool recordingId, bool noteId})
    >;
typedef $$DoneToDosTableCreateCompanionBuilder =
    DoneToDosCompanion Function({
      required int recordingId,
      required String lineKey,
      required int doneAt,
      Value<int> rowid,
    });
typedef $$DoneToDosTableUpdateCompanionBuilder =
    DoneToDosCompanion Function({
      Value<int> recordingId,
      Value<String> lineKey,
      Value<int> doneAt,
      Value<int> rowid,
    });

final class $$DoneToDosTableReferences
    extends BaseReferences<_$AppDatabase, $DoneToDosTable, DoneToDoRow> {
  $$DoneToDosTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $RecordingsTable _recordingIdTable(_$AppDatabase db) =>
      db.recordings.createAlias('done_to_dos__recording_id__recordings__id');

  $$RecordingsTableProcessedTableManager get recordingId {
    final $_column = $_itemColumn<int>('recording_id')!;

    final manager = $$RecordingsTableTableManager(
      $_db,
      $_db.recordings,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_recordingIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$DoneToDosTableFilterComposer
    extends Composer<_$AppDatabase, $DoneToDosTable> {
  $$DoneToDosTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get lineKey => $composableBuilder(
    column: $table.lineKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get doneAt => $composableBuilder(
    column: $table.doneAt,
    builder: (column) => ColumnFilters(column),
  );

  $$RecordingsTableFilterComposer get recordingId {
    final $$RecordingsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableFilterComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DoneToDosTableOrderingComposer
    extends Composer<_$AppDatabase, $DoneToDosTable> {
  $$DoneToDosTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get lineKey => $composableBuilder(
    column: $table.lineKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get doneAt => $composableBuilder(
    column: $table.doneAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$RecordingsTableOrderingComposer get recordingId {
    final $$RecordingsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableOrderingComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DoneToDosTableAnnotationComposer
    extends Composer<_$AppDatabase, $DoneToDosTable> {
  $$DoneToDosTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get lineKey =>
      $composableBuilder(column: $table.lineKey, builder: (column) => column);

  GeneratedColumn<int> get doneAt =>
      $composableBuilder(column: $table.doneAt, builder: (column) => column);

  $$RecordingsTableAnnotationComposer get recordingId {
    final $$RecordingsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.recordingId,
      referencedTable: $db.recordings,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$RecordingsTableAnnotationComposer(
            $db: $db,
            $table: $db.recordings,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DoneToDosTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DoneToDosTable,
          DoneToDoRow,
          $$DoneToDosTableFilterComposer,
          $$DoneToDosTableOrderingComposer,
          $$DoneToDosTableAnnotationComposer,
          $$DoneToDosTableCreateCompanionBuilder,
          $$DoneToDosTableUpdateCompanionBuilder,
          (DoneToDoRow, $$DoneToDosTableReferences),
          DoneToDoRow,
          PrefetchHooks Function({bool recordingId})
        > {
  $$DoneToDosTableTableManager(_$AppDatabase db, $DoneToDosTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DoneToDosTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DoneToDosTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DoneToDosTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> recordingId = const Value.absent(),
                Value<String> lineKey = const Value.absent(),
                Value<int> doneAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DoneToDosCompanion(
                recordingId: recordingId,
                lineKey: lineKey,
                doneAt: doneAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int recordingId,
                required String lineKey,
                required int doneAt,
                Value<int> rowid = const Value.absent(),
              }) => DoneToDosCompanion.insert(
                recordingId: recordingId,
                lineKey: lineKey,
                doneAt: doneAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DoneToDosTable, DoneToDoRow>(table),
                  $$DoneToDosTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({recordingId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (recordingId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.recordingId,
                                referencedTable: $$DoneToDosTableReferences
                                    ._recordingIdTable(db),
                                referencedColumn: $$DoneToDosTableReferences
                                    ._recordingIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$DoneToDosTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DoneToDosTable,
      DoneToDoRow,
      $$DoneToDosTableFilterComposer,
      $$DoneToDosTableOrderingComposer,
      $$DoneToDosTableAnnotationComposer,
      $$DoneToDosTableCreateCompanionBuilder,
      $$DoneToDosTableUpdateCompanionBuilder,
      (DoneToDoRow, $$DoneToDosTableReferences),
      DoneToDoRow,
      PrefetchHooks Function({bool recordingId})
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$RecordingsTableTableManager get recordings =>
      $$RecordingsTableTableManager(_db, _db.recordings);
  $$SpeakersTableTableManager get speakers =>
      $$SpeakersTableTableManager(_db, _db.speakers);
  $$TranscriptSegmentsTableTableManager get transcriptSegments =>
      $$TranscriptSegmentsTableTableManager(_db, _db.transcriptSegments);
  $$NotesTableTableManager get notes =>
      $$NotesTableTableManager(_db, _db.notes);
  $SegmentSearchTableManager get segmentSearch =>
      $SegmentSearchTableManager(_db, _db.segmentSearch);
  $NoteSearchTableManager get noteSearch =>
      $NoteSearchTableManager(_db, _db.noteSearch);
  $$WikiEntriesTableTableManager get wikiEntries =>
      $$WikiEntriesTableTableManager(_db, _db.wikiEntries);
  $WikiSearchTableManager get wikiSearch =>
      $WikiSearchTableManager(_db, _db.wikiSearch);
  $AliasSearchTableManager get aliasSearch =>
      $AliasSearchTableManager(_db, _db.aliasSearch);
  $$WikiAliasesTableTableManager get wikiAliases =>
      $$WikiAliasesTableTableManager(_db, _db.wikiAliases);
  $$CorrectionsTableTableManager get corrections =>
      $$CorrectionsTableTableManager(_db, _db.corrections);
  $$ModelsTableTableManager get models =>
      $$ModelsTableTableManager(_db, _db.models);
  $$SettingsTableTableManager get settings =>
      $$SettingsTableTableManager(_db, _db.settings);
  $$SpeakerSamplesTableTableManager get speakerSamples =>
      $$SpeakerSamplesTableTableManager(_db, _db.speakerSamples);
  $$WikiLinksTableTableManager get wikiLinks =>
      $$WikiLinksTableTableManager(_db, _db.wikiLinks);
  $$WikiSuggestionsTableTableManager get wikiSuggestions =>
      $$WikiSuggestionsTableTableManager(_db, _db.wikiSuggestions);
  $$AskThreadsTableTableManager get askThreads =>
      $$AskThreadsTableTableManager(_db, _db.askThreads);
  $$AskTurnsTableTableManager get askTurns =>
      $$AskTurnsTableTableManager(_db, _db.askTurns);
  $$PassageEmbeddingsTableTableManager get passageEmbeddings =>
      $$PassageEmbeddingsTableTableManager(_db, _db.passageEmbeddings);
  $$DoneToDosTableTableManager get doneToDos =>
      $$DoneToDosTableTableManager(_db, _db.doneToDos);
}

class SearchSegmentsResult {
  final int id;
  final int recordingId;
  final int idx;
  final int startMs;
  final int? speakerId;
  final String title;
  final int startedAt;
  final String? snip;
  final double score;
  SearchSegmentsResult({
    required this.id,
    required this.recordingId,
    required this.idx,
    required this.startMs,
    this.speakerId,
    required this.title,
    required this.startedAt,
    this.snip,
    required this.score,
  });
}

typedef SearchSegments$only =
    Expression<bool> Function(
      SegmentSearch segment_search,
      $TranscriptSegmentsTable s,
      $RecordingsTable r,
    );

class SearchNotesResult {
  final int id;
  final int? recordingId;
  final String title;
  final NoteKind kind;
  final String? generatedBy;
  final String? snip;
  final double score;
  SearchNotesResult({
    required this.id,
    this.recordingId,
    required this.title,
    required this.kind,
    this.generatedBy,
    this.snip,
    required this.score,
  });
}

typedef SearchNotes$only =
    Expression<bool> Function(
      NoteSearch note_search,
      $NotesTable n,
      $RecordingsTable r,
    );

class FindSegmentsResult {
  final int id;
  final int recordingId;
  final int startMs;
  final double score;
  final int matches;
  FindSegmentsResult({
    required this.id,
    required this.recordingId,
    required this.startMs,
    required this.score,
    required this.matches,
  });
}

class HighlightSegmentsResult {
  final int id;
  final String? marked;
  HighlightSegmentsResult({required this.id, this.marked});
}

class FindRecordingNotesResult {
  final int id;
  final int? recordingId;
  final String title;
  final NoteKind kind;
  final String? marked;
  final double score;
  FindRecordingNotesResult({
    required this.id,
    this.recordingId,
    required this.title,
    required this.kind,
    this.marked,
    required this.score,
  });
}

class SearchWikiResult {
  final int id;
  final WikiKind kind;
  final String canonicalName;
  final String slug;
  final String? summary;
  final String? snip;
  final double score;
  SearchWikiResult({
    required this.id,
    required this.kind,
    required this.canonicalName,
    required this.slug,
    this.summary,
    this.snip,
    required this.score,
  });
}

class SearchWikiAliasesResult {
  final int id;
  final WikiKind kind;
  final String canonicalName;
  final String slug;
  final String? summary;
  final String alias;
  final double score;
  SearchWikiAliasesResult({
    required this.id,
    required this.kind,
    required this.canonicalName,
    required this.slug,
    this.summary,
    required this.alias,
    required this.score,
  });
}

class GrepCandidatesResult {
  final int id;
  final int recordingId;
  final int idx;
  final int startMs;
  final String rawText;
  final String? cleanedText;
  final String title;
  final int startedAt;
  GrepCandidatesResult({
    required this.id,
    required this.recordingId,
    required this.idx,
    required this.startMs,
    required this.rawText,
    this.cleanedText,
    required this.title,
    required this.startedAt,
  });
}

class GrepScanAllResult {
  final int id;
  final int recordingId;
  final int idx;
  final int startMs;
  final String rawText;
  final String? cleanedText;
  final String title;
  final int startedAt;
  GrepScanAllResult({
    required this.id,
    required this.recordingId,
    required this.idx,
    required this.startMs,
    required this.rawText,
    this.cleanedText,
    required this.title,
    required this.startedAt,
  });
}

class GrepContextResult {
  final int id;
  final int idx;
  final int startMs;
  final String rawText;
  final String? cleanedText;
  GrepContextResult({
    required this.id,
    required this.idx,
    required this.startMs,
    required this.rawText,
    this.cleanedText,
  });
}
