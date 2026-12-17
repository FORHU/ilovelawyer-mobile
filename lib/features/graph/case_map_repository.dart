import '../cases/case_repository.dart';
import 'case_map.dart';

// The case map's two routes (ilovelawyer-api, client-case-map.controller.ts), as the web client's
// case-map-query.ts uses them. Plain reads and one visit stamp; no AI runs here.

/// The device's time zone as the API's ?tz= takes it (an IANA name): its own name when the system
/// gives one, else the whole-hour Etc/GMT zone for its offset. Null for a half-hour offset, which
/// the API then counts in UTC.
String? deviceTimeZone([DateTime? at]) {
  final now = at ?? DateTime.now();
  final name = now.timeZoneName;
  if (name.contains('/')) return name;
  final offset = now.timeZoneOffset;
  if (offset == Duration.zero) return 'UTC';
  if (offset.inMinutes % 60 != 0) return null;
  // Etc/GMT zones count the other way: UTC+8 is Etc/GMT-8.
  final hours = offset.inHours;
  return 'Etc/GMT${hours > 0 ? '-' : '+'}${hours.abs()}';
}

class CaseMapRepository {
  const CaseMapRepository(this.request);
  final CaseRequest request;

  static String _map(String caseId) =>
      '/client/cases/${Uri.encodeComponent(caseId)}/map';

  /// The case's map; [timeZone] makes the API count a date's days left (and Needs you) from the
  /// client's own today.
  Future<CaseMap> caseMap(String caseId, {String? timeZone}) async {
    final query = timeZone == null
        ? ''
        : '?tz=${Uri.encodeQueryComponent(timeZone)}';
    final data = await request('GET', '${_map(caseId)}$query');
    return CaseMap.from(
      data is Map ? data.cast<String, dynamic>() : const <String, dynamic>{},
    );
  }

  /// Stores this visit; answers with the one before it (null on a first visit).
  Future<String?> markVisit(String caseId) async {
    final data = await request('POST', '${_map(caseId)}/visit');
    final previous = data is Map ? data['previousVisitAt'] : null;
    return previous is String ? previous : null;
  }
}
