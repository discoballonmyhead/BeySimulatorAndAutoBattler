/// Small, defensive helpers for turning a raw JSON row (as produced by the
/// Apps Script generic sheet-to-JSON reader — keys are exactly whatever the
/// sheet's header row says) into typed values.
///
/// Deliberately tolerant: a sync should never crash the app because one
/// cell was blank or one header was capitalised differently. Bad/missing
/// values degrade to null/false/0-length rather than throwing.
library;

/// Case-insensitive key lookup — Apps Script preserves the header's exact
/// casing, so this protects against small drift between the sheet and the
/// key names below without needing a hardcoded alias per field.
dynamic ciGet(Map<String, dynamic> row, String key) {
  for (final k in row.keys) {
    if (k.toLowerCase() == key.toLowerCase()) return row[k];
  }
  return null;
}

/// Tries each key in order, case-insensitively, returning the first
/// non-null hit. Used where a column has been renamed between examples
/// (e.g. bits' `Weight` → `mass`) or where the sheet's own header has a
/// known typo (e.g. `integratedRathet`), so both spellings are accepted.
dynamic firstOf(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = ciGet(row, key);
    if (value != null) return value;
  }
  return null;
}

String requiredString(Map<String, dynamic> row, String key) =>
    (ciGet(row, key) ?? '').toString().trim();

String? nullableString(dynamic raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

double? parseDouble(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

int? parseInt(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toInt();
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  return int.tryParse(s) ?? double.tryParse(s)?.toInt();
}

bool parseBool(dynamic raw) {
  if (raw == null) return false;
  if (raw is bool) return raw;
  final s = raw.toString().trim().toLowerCase();
  return s == 'true' || s == '1' || s == 'yes';
}
