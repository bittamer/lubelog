import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart' show Options;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/platform/page.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/api/transport.dart';
import '../../../core/l10n/units.dart';
import '../domain/export_selection.dart';

final exportApiProvider = Provider((ref) => ExportApi(ref.watch(apiProvider)));

/// Spreadsheets the server makes from its own records. Every failure is an [ApiFailure].
class ExportApi {
  const ExportApi(this._api);
  final OdometrixApi _api;

  // Years of history take a while on a slow connection.
  static Options get _patient => Options(receiveTimeout: const Duration(minutes: 3));

  /// Null when no record matches, so that nobody saves an empty file.
  Future<Uint8List?> history(String garageId, HistoryExport wanted, String language) => ApiFailure.guard(() async {
    final filter = wanted.filter;
    return _file(
      await _api.exports.exportHistory(
        garageId: garageId,
        vehicleId: wanted.vehicleId,
        search: filter.hasQuery ? filter.query.trim() : null,
        types: [for (final type in filter.types) ExportHistoryTypesItem.fromJson(type.value)],
        maintenanceCategories: [
          for (final category in filter.maintenanceCategories)
            ExportHistoryMaintenanceCategoriesItem.fromJson(category.value),
        ],
        expenseCategories: [
          for (final category in filter.expenseCategories) ExportHistoryExpenseCategoriesItem.fromJson(category.value),
        ],
        tags: filter.tags.toList(),
        fuelGrade: filter.fuelGrade,
        start: wanted.start,
        end: wanted.end,
        timeZone: timeZone,
        language: ExportHistoryLanguage.fromJson(language),
        options: _patient,
      ),
    );
  });

  /// The records behind a tab, or with [results] what the tab makes of them.
  Future<Uint8List?> stats(
    String garageId,
    StatsExport wanted,
    String language,
    Units units, {
    required bool results,
  }) => ApiFailure.guard(
    () async => _file(
      await _api.exports.exportStats(
        garageId: garageId,
        dataset: ExportStatsDataset.fromJson(wanted.tab.name),
        content: results ? ExportStatsContent.results : ExportStatsContent.records,
        vehicleId: wanted.vehicleId,
        activeOnly: wanted.activeOnly,
        period: wanted.span == null ? ExportStatsPeriod.allTime : ExportStatsPeriod.custom,
        start: wanted.span?.start.iso,
        end: wanted.span?.end.iso,
        task: wanted.task,
        timeZone: timeZone,
        language: ExportStatsLanguage.fromJson(language),
        distanceUnit: ExportStatsDistanceUnit.fromJson(units.distance.name),
        volumeUnit: ExportStatsVolumeUnit.fromJson(units.volume.name),
        options: _patient,
      ),
    ),
  );

  /// Reading the answer as text drops the mark that tells Excel its encoding, so put it back.
  static Uint8List? _file(String text) {
    final headings = text.indexOf('\r\n');
    if (headings < 0) throw const ApiFailure(ApiFailure.unreachable);
    return headings + 2 == text.length ? null : utf8.encode('\ufeff$text');
  }

  /// The printable page with the same records, in this person's language and theme.
  static String printPage(String garageId, HistoryExport wanted, {required String language, String? theme}) {
    final filter = wanted.filter;
    final address = Uri(
      path: '/print/garages/$garageId/history/',
      queryParameters: {
        'vehicle_id': ?wanted.vehicleId,
        if (filter.hasQuery) 'search': filter.query.trim(),
        if (filter.types.isNotEmpty) 'types': [for (final type in filter.types) type.value],
        if (filter.maintenanceCategories.isNotEmpty)
          'maintenance_categories': [for (final category in filter.maintenanceCategories) category.value],
        if (filter.expenseCategories.isNotEmpty)
          'expense_categories': [for (final category in filter.expenseCategories) category.value],
        if (filter.tags.isNotEmpty) 'tags': filter.tags.toList(),
        'fuel_grade': ?filter.fuelGrade,
        'start': ?wanted.start,
        'end': ?wanted.end,
        'time_zone': ?timeZone,
        'language': language,
        'theme': ?theme,
      },
    );
    return '$pageOrigin$address';
  }
}
