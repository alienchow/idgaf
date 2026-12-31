import 'package:collection/collection.dart';
import 'package:uuid/uuid.dart';

import '../agent/agent_safety.dart';
import '../data/exercise_catalog.dart';
import '../models/models.dart';
import 'app_storage.dart';

class FitNotesImportResult {
  const FitNotesImportResult({
    required this.sessions,
    required this.newCustomExercises,
    required this.rowsImported,
    required this.rowsSkipped,
    this.warnings = const [],
  });

  final List<WorkoutSession> sessions;
  final List<Exercise> newCustomExercises;
  final int rowsImported;
  final int rowsSkipped;
  final List<String> warnings;
}

/// RFC-4180 compliant FitNotes CSV importer & exporter.
///
/// Header format:
/// `Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment`
class FitNotesCsvCodec {
  FitNotesCsvCodec._();

  static const String header =
      'Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment';

  static const double _lbsToKg = 0.45359237;
  static const Uuid _uuid = Uuid();

  /// Parses a FitNotes CSV export into [WorkoutSession]s grouped by date,
  /// auto-matching exercises against [ExerciseCatalog] (including aliases) or
  /// [existingExercises] and creating custom exercises for any unmatched names.
  static FitNotesImportResult importCsv(
    String csvContent, {
    required List<Exercise> existingExercises,
    String routineId = 'routine_ppl_gym',
  }) {
    if (csvContent.isEmpty ||
        csvContent.length > AppStateSnapshot.maxImportBytes) {
      return const FitNotesImportResult(
        sessions: [],
        newCustomExercises: [],
        rowsImported: 0,
        rowsSkipped: 0,
        warnings: ['CSV content is empty or exceeds maximum 5 MiB limit.'],
      );
    }

    final rows = _parseCsvRows(csvContent);
    if (rows.length < 2) {
      return const FitNotesImportResult(
        sessions: [],
        newCustomExercises: [],
        rowsImported: 0,
        rowsSkipped: 0,
        warnings: ['CSV contains no data rows.'],
      );
    }

    final headerCols =
        rows.first.map((c) => c.trim().toLowerCase()).toList();
    int colIdx(String name) => headerCols.indexOf(name.toLowerCase());

    final dateIdx = colIdx('date');
    final exIdx = colIdx('exercise');
    final catIdx = colIdx('category');
    final weightIdx = colIdx('weight');
    final unitIdx = colIdx('weight unit');
    final repsIdx = colIdx('reps');
    final distIdx = colIdx('distance');
    final distUnitIdx = colIdx('distance unit');
    final timeIdx = colIdx('time');
    final commentIdx = colIdx('comment');

    if (dateIdx < 0 || exIdx < 0) {
      return FitNotesImportResult(
        sessions: const [],
        newCustomExercises: const [],
        rowsImported: 0,
        rowsSkipped: rows.length - 1,
        warnings: const ['Missing required FitNotes columns ("Date", "Exercise").'],
      );
    }

    final existingByNormName = <String, Exercise>{
      for (final e in existingExercises) _norm(e.name): e,
    };
    final createdByNormName = <String, Exercise>{};
    final newCustomExercises = <Exercise>[];

    // Group rows by ISO date string (YYYY-MM-DD)
    final sessionsByDate = <String, _SessionAccumulator>{};
    var rowsImported = 0;
    var rowsSkipped = 0;
    final warnings = <String>[];

    String cell(List<String> row, int idx) =>
        (idx >= 0 && idx < row.length) ? row[idx].trim() : '';

    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((c) => c.trim().isEmpty)) continue;

      final rawDate = cell(row, dateIdx);
      final rawExercise = AgentSafety.sanitizeText(cell(row, exIdx));
      final rawCategory = AgentSafety.sanitizeText(cell(row, catIdx));
      final parsedDate = DateTime.tryParse(rawDate);
      if (parsedDate == null || rawExercise.isEmpty) {
        rowsSkipped++;
        continue;
      }

      final dateKey =
          '${parsedDate.year.toString().padLeft(4, '0')}-${parsedDate.month.toString().padLeft(2, '0')}-${parsedDate.day.toString().padLeft(2, '0')}';
      final acc = sessionsByDate.putIfAbsent(
        dateKey,
        () => _SessionAccumulator(date: parsedDate),
      );

      final rawWeight = double.tryParse(cell(row, weightIdx));
      final rawUnit = cell(row, unitIdx).toLowerCase();
      final rawReps = int.tryParse(cell(row, repsIdx));
      final rawDist = double.tryParse(cell(row, distIdx));
      final rawDistUnit = cell(row, distUnitIdx).toLowerCase();
      final rawTime = cell(row, timeIdx);
      final comment = AgentSafety.sanitizeText(cell(row, commentIdx));

      final isCardio = rawCategory.toLowerCase() == 'cardio' ||
          (rawReps == null && (rawDist != null || rawTime.isNotEmpty));

      if (isCardio) {
        final distMeters = _toMeters(rawDist, rawDistUnit);
        final durationSec = _parseDurationSeconds(rawTime);
        final minutes = durationSec != null
            ? (durationSec / 60.0).round().clamp(1, 240)
            : 15;
        final block = CardioBlock(
          id: _uuid.v4(),
          phase: acc.warmupCardio == null
              ? CardioPhase.warmup
              : CardioPhase.cooldown,
          type: _guessCardioType(rawExercise),
          targetMinutes: minutes,
          actualMinutes: minutes,
          distanceMeters: distMeters,
          durationSeconds: durationSec,
          completed: true,
          notes: comment.isNotEmpty ? comment : rawExercise,
        );
        if (acc.warmupCardio == null) {
          acc.warmupCardio = block;
        } else {
          acc.postCardio = block;
        }
        rowsImported++;
        continue;
      }

      // Strength set row: skip malformed rows without valid positive reps
      if (rawReps == null || rawReps <= 0) {
        rowsSkipped++;
        continue;
      }

      final exercise = _resolveOrCreateExercise(
        rawName: rawExercise,
        rawCategory: rawCategory,
        existingByNormName: existingByNormName,
        createdByNormName: createdByNormName,
        newCustomExercises: newCustomExercises,
      );

      var weightKg = rawWeight != null && rawWeight.isFinite && rawWeight >= 0
          ? rawWeight
          : 0.0;
      if (rawUnit == 'lbs' || rawUnit == 'lb') {
        weightKg = double.parse((weightKg * _lbsToKg).toStringAsFixed(2));
      }
      final reps = rawReps.clamp(1, 100);

      final exSets = acc.setsByExerciseId.putIfAbsent(exercise.id, () => []);
      exSets.add(
        SetEntry(
          id: _uuid.v4(),
          setNumber: exSets.length + 1,
          weightKg: weightKg.clamp(0.0, 500.0),
          targetReps: reps,
          actualReps: reps,
          completed: true,
          comment: comment.isNotEmpty ? comment : null,
        ),
      );
      rowsImported++;
    }

    final sortedKeys = sessionsByDate.keys.toList()..sort();
    final sessions = <WorkoutSession>[];
    for (final key in sortedKeys) {
      final acc = sessionsByDate[key]!;
      final logs = <WorkoutExerciseLog>[];
      for (final entry in acc.setsByExerciseId.entries) {
        final sets = _flagWarmupRampUpSets(entry.value);
        final firstWorking = sets.firstWhereOrNull((s) => !s.isWarmup);
        logs.add(
          WorkoutExerciseLog(
            id: _uuid.v4(),
            exerciseId: entry.key,
            sets: sets,
            desiredReps: (firstWorking ?? sets.first).targetReps,
          ),
        );
      }
      if (logs.isEmpty && acc.warmupCardio == null && acc.postCardio == null) {
        continue;
      }
      sessions.add(
        WorkoutSession(
          id: 'fitnotes_${key}_${_uuid.v4().substring(0, 6)}',
          routineId: routineId,
          trainingDayId: 'fitnotes_import',
          dayName: 'FitNotes ($key)',
          startedAt: acc.date,
          completedAt: acc.date.add(const Duration(minutes: 55)),
          warmupCardio: acc.warmupCardio,
          postCardio: acc.postCardio,
          exercises: logs,
        ),
      );
    }

    return FitNotesImportResult(
      sessions: sessions,
      newCustomExercises: newCustomExercises,
      rowsImported: rowsImported,
      rowsSkipped: rowsSkipped,
      warnings: warnings,
    );
  }

  /// Auto-detects ascending ramp-up warm-up sets strictly below `72%` of an
  /// exercise's session top working weight (occurring before the top set, when
  /// either `>= 2` ascending steps exist or top weight `>= 20 kg`).
  /// Bodyweight (`0 kg`), single-weight sets, and back-off/drop sets AFTER the
  /// top working set are never flagged as warm-up.
  static List<SetEntry> _flagWarmupRampUpSets(List<SetEntry> sets) {
    if (sets.length < 2) return sets;

    var maxWeight = 0.0;
    var firstTopIdx = -1;
    for (var i = 0; i < sets.length; i++) {
      final w = sets[i].weightKg;
      if (w.isFinite && w > maxWeight) {
        maxWeight = w;
        firstTopIdx = i;
      }
    }

    // Bodyweight-only or top set is already the very first set (e.g. single-weight
    // straight sets or descending drop/back-off pyramid).
    if (maxWeight <= 0.0 || firstTopIdx <= 0) {
      return sets;
    }

    // Count strictly ascending weight steps leading up to the first top set.
    var ascendingSteps = 0;
    var lastPositiveWeight = 0.0;
    for (var i = 0; i <= firstTopIdx; i++) {
      final w = sets[i].weightKg;
      if (w <= 0.0) continue;
      if (lastPositiveWeight > 0.0 && w > lastPositiveWeight) {
        ascendingSteps++;
      }
      if (w > lastPositiveWeight) {
        lastPositiveWeight = w;
      }
    }

    if (ascendingSteps < 2 && maxWeight < 20.0) {
      return sets;
    }

    final threshold = maxWeight * 0.72;
    var maxSeenSoFar = 0.0;
    final out = <SetEntry>[];
    for (var i = 0; i < sets.length; i++) {
      final s = sets[i];
      final w = s.weightKg;
      final isAscendingRampUp = i < firstTopIdx &&
          w > 0.0 &&
          w < threshold &&
          w >= maxSeenSoFar;
      if (w > maxSeenSoFar) {
        maxSeenSoFar = w;
      }
      out.add(isAscendingRampUp ? s.copyWith(isWarmup: true) : s);
    }
    return out;
  }

  /// Exports [sessions] to FitNotes-compatible CSV with formula-injection safety.
  static String exportCsv(
    List<WorkoutSession> sessions,
    Map<String, Exercise> exerciseLookup, {
    WeightUnit unit = WeightUnit.kg,
  }) {
    final buf = StringBuffer()..writeln(header);
    final sorted = [...sessions]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));

    for (final session in sorted) {
      final d = session.startedAt;
      final dateStr =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      for (final cardio in [session.warmupCardio, session.postCardio]) {
        if (cardio == null || !cardio.completed) continue;
        final dist = cardio.distanceMeters != null
            ? cardio.distanceMeters!.toStringAsFixed(1)
            : '';
        final distUnit = cardio.distanceMeters != null ? 'm' : '';
        final totalSec =
            cardio.durationSeconds ?? ((cardio.actualMinutes ?? cardio.targetMinutes) * 60);
        final timeStr = _formatDurationSeconds(totalSec);
        buf.writeln([
          dateStr,
          _csvCell(cardio.type.label),
          'Cardio',
          '',
          '',
          '',
          dist,
          distUnit,
          timeStr,
          _csvCell(cardio.notes ?? ''),
        ].join(','));
      }

      for (final log in session.exercises) {
        final ex = exerciseLookup[log.exerciseId];
        final name = ex?.name ?? log.exerciseId;
        final category = _muscleToFitNotesCategory(
          ex?.primaryMuscle ?? MuscleGroup.fullBody,
        );
        for (final set in log.sets) {
          if (!set.completed || set.isWarmup) continue;
          final weightOut = unit == WeightUnit.lb
              ? (set.weightKg / _lbsToKg).toStringAsFixed(1)
              : set.weightKg.toStringAsFixed(2);
          final unitStr = unit == WeightUnit.lb ? 'lbs' : 'kgs';
          buf.writeln([
            dateStr,
            _csvCell(name),
            category,
            weightOut,
            unitStr,
            set.effectiveReps.toString(),
            '',
            '',
            '',
            _csvCell(set.comment ?? ''),
          ].join(','));
        }
      }
    }
    return buf.toString();
  }

  static Exercise _resolveOrCreateExercise({
    required String rawName,
    required String rawCategory,
    required Map<String, Exercise> existingByNormName,
    required Map<String, Exercise> createdByNormName,
    required List<Exercise> newCustomExercises,
  }) {
    final catalogMatch = ExerciseCatalog.matchByNameOrAlias(rawName);
    if (catalogMatch != null) return catalogMatch;

    final key = _norm(rawName);
    final existing = existingByNormName[key] ?? createdByNormName[key];
    if (existing != null) return existing;

    final muscle = _categoryToMuscle(rawCategory);
    final equipment = _guessEquipment(rawName);
    final custom = Exercise(
      id: 'ex_fn_${_uuid.v4().substring(0, 8)}',
      name: rawName,
      primaryMuscle: muscle,
      equipment: equipment,
      instructions: const ['Imported from FitNotes workout log.'],
      formCues: const ['Maintain controlled tempo and full range of motion.'],
      isCustom: true,
      isBodyweight: equipment == EquipmentType.bodyweight,
    );
    createdByNormName[key] = custom;
    newCustomExercises.add(custom);
    return custom;
  }

  static String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  static MuscleGroup _categoryToMuscle(String cat) {
    return switch (cat.trim().toLowerCase()) {
      'chest' => MuscleGroup.chest,
      'back' => MuscleGroup.back,
      'legs' => MuscleGroup.legs,
      'shoulders' => MuscleGroup.shoulders,
      'biceps' => MuscleGroup.biceps,
      'triceps' => MuscleGroup.triceps,
      'abs' || 'core' => MuscleGroup.core,
      'cardio' => MuscleGroup.cardio,
      _ => MuscleGroup.fullBody,
    };
  }

  static String _muscleToFitNotesCategory(MuscleGroup m) {
    return switch (m) {
      MuscleGroup.chest => 'Chest',
      MuscleGroup.back => 'Back',
      MuscleGroup.legs => 'Legs',
      MuscleGroup.shoulders => 'Shoulders',
      MuscleGroup.biceps => 'Biceps',
      MuscleGroup.triceps => 'Triceps',
      MuscleGroup.core => 'Abs',
      MuscleGroup.cardio => 'Cardio',
      MuscleGroup.fullBody => 'Full Body',
    };
  }

  static EquipmentType _guessEquipment(String name) {
    final n = name.toLowerCase();
    if (n.contains('cable') || n.contains('rope') || n.contains('pulldown')) {
      return EquipmentType.cable;
    }
    if (n.contains('dumbbell') || n.contains('db ')) {
      return EquipmentType.dumbbell;
    }
    if (n.contains('barbell') || n.contains('ez-bar') || n.contains('t-bar')) {
      return EquipmentType.barbell;
    }
    if (n.contains('machine') ||
        n.contains('press') ||
        n.contains('iso-lateral') ||
        n.contains('hack')) {
      return EquipmentType.machine;
    }
    if (n.contains('kettlebell')) return EquipmentType.kettlebell;
    if (n.contains('band')) return EquipmentType.band;
    return EquipmentType.bodyweight;
  }

  static CardioType _guessCardioType(String name) {
    final n = name.toLowerCase();
    if (n.contains('incline')) return CardioType.inclineWalk;
    if (n.contains('run') || n.contains('treadmill')) return CardioType.treadmill;
    if (n.contains('bike') || n.contains('cycl')) return CardioType.cycling;
    if (n.contains('row')) return CardioType.rowing;
    if (n.contains('elliptical')) return CardioType.elliptical;
    if (n.contains('stair')) return CardioType.stairmaster;
    if (n.contains('jump')) return CardioType.jumpRope;
    if (n.contains('hiit')) return CardioType.hiit;
    return CardioType.other;
  }

  static double? _toMeters(double? dist, String unit) {
    if (dist == null || !dist.isFinite || dist < 0) return null;
    return switch (unit) {
      'km' => double.parse((dist * 1000.0).toStringAsFixed(1)),
      'mi' || 'miles' => double.parse((dist * 1609.344).toStringAsFixed(1)),
      _ => double.parse(dist.toStringAsFixed(1)),
    };
  }

  static int? _parseDurationSeconds(String raw) {
    if (raw.isEmpty) return null;
    final parts = raw.split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null || p < 0)) return null;
    if (parts.length == 3) {
      return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    }
    if (parts.length == 2) {
      return parts[0]! * 60 + parts[1]!;
    }
    return null;
  }

  static String _formatDurationSeconds(int totalSec) {
    final clamped = totalSec.clamp(0, 86400);
    final h = clamped ~/ 3600;
    final m = (clamped % 3600) ~/ 60;
    final s = clamped % 60;
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  /// Quotes a CSV cell and neutralizes spreadsheet formula injection (`=`, `+`, `-`, `@`),
  /// including leading tabs or spaces before formula triggers.
  static String _csvCell(String raw) {
    var safe = raw
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('\t', ' ');
    final trimmed = safe.trimLeft();
    if (trimmed.isNotEmpty &&
        (trimmed.startsWith('=') ||
            trimmed.startsWith('+') ||
            trimmed.startsWith('-') ||
            trimmed.startsWith('@'))) {
      safe = "'$safe";
    }
    final escaped = safe.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// Minimal RFC-4180 CSV parser handling quoted fields, escaped quotes, and CRLF.
  static List<List<String>> _parseCsvRows(String input) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(field.toString());
          field.clear();
        } else if (ch == '\r') {
          if (i + 1 < input.length && input[i + 1] == '\n') i++;
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else if (ch == '\n') {
          currentRow.add(field.toString());
          field.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      rows.add(currentRow);
    }
    return rows.whereNot((r) => r.length == 1 && r.first.trim().isEmpty).toList();
  }
}

class _SessionAccumulator {
  _SessionAccumulator({required this.date});

  final DateTime date;
  CardioBlock? warmupCardio;
  CardioBlock? postCardio;
  final Map<String, List<SetEntry>> setsByExerciseId = {};
}
