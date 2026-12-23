import 'dart:async';
import 'dart:math' as math;

import 'chosen_lawyer.dart';
import 'consultation_consent.dart';
import 'consultation_evidence.dart';
import 'evidence.dart';
import 'evidence_file_card.dart';
import '../../core/app_socket.dart';
import '../../design_system/theme.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../cases/case_repository.dart';
import '../../core/network/api_client.dart';
import '../cases/client_shell.dart';
import '../cases/intake_overview.dart' show initialsOf;
import '../cases/lawyer_tab.dart' show moneyText;
import '../documents/case_documents.dart';
import '../documents/original_preview.dart';

class ConsultationRequestPage extends StatefulWidget {
  const ConsultationRequestPage({
    super.key,
    required this.request,
    required this.tenant,
    this.lawyer,
    this.caseId,
    this.requestId,
    this.documents,
  });
  final CaseRequest request;
  final String tenant;
  final Json? lawyer;
  final String? caseId, requestId;
  final DocumentsRepository? documents;
  @override
  State<ConsultationRequestPage> createState() => _ConsultationRequestState();
}

class _ConsultationRequestState extends State<ConsultationRequestPage>
    with WidgetsBindingObserver {
  final note = TextEditingController(),
      names = TextEditingController(),
      message = TextEditingController();
  bool evidenceSharing = false;
  bool evidenceRefreshing = false,
      evidenceFresh = true,
      evidenceInFlight = false;
  int evidenceVersion = 0, evidenceRequest = 0;
  Timer? evidencePoll;
  StreamSubscription<LiveEvent>? liveEvents;
  AppSocket? liveSocket;
  int pollTicks = 0;

  Future<void> refreshEvidence({bool suspendActions = false}) async {
    if (id == null || busy || (!evidenceSharing && !suspendActions)) return;
    final repo = EvidenceScope.of(context);
    if (repo == null) return;
    final generation = repo.session.generation;
    if (evidenceInFlight && !suspendActions) return;
    evidenceInFlight = true;
    final request = ++evidenceRequest;
    final path = item;
    if (suspendActions) setState(() => evidenceRefreshing = true);
    bool current() =>
        mounted &&
        request == evidenceRequest &&
        path == item &&
        generation == repo.session.generation;
    try {
      final page = await widget
          .request('GET', '$path/messages?limit=100')
          .timeout(const Duration(seconds: 8));
      if (!current()) return;
      final next = (page['data'] as List).cast<Json>();
      setState(() {
        messages = next;
        evidenceSharing = page['evidenceSharing'] == true;
        evidenceFresh = true;
        evidenceVersion++;
      });
    } catch (_) {
      if (current()) setState(() => evidenceFresh = false);
    } finally {
      if (current()) {
        setState(() {
          evidenceRefreshing = false;
          evidenceInFlight = false;
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (evidenceSharing) {
      unawaited(refreshEvidence(suspendActions: true));
    } else if (tracksScopedConsent && pendingConsent == null) {
      if (busy) {
        reloadConsentOnResume = true;
      } else {
        unawaited(load());
      }
    }
  }

  List<Json> cases = [], messages = [];
  Json? consent, eligibility, detail, profile, preview;
  final sharedFiles = <String>{};
  bool openingOriginal = false;

  /// Uploaded files the lawyer will not receive (or may not, while still being
  /// read). UK/KR come from the consultation preview, PH from its own endpoint.
  List<Json> excluded = [];
  String noticeKey = '';
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? notice;
  ScaffoldMessengerState? messenger;

  static List<Json> parseExcluded(Object? raw) => [
    if (raw is List)
      for (final row in raw)
        if (row is Map && row['id'] is String && row['name'] is String)
          {
            'id': row['id'],
            'name': row['name'],
            'reason': row['reason'] is String ? row['reason'] : '',
          },
  ];

  Future<List<Json>> excludedForPh(String caseId) async {
    try {
      final result = await widget.request(
        'GET',
        '/client/cases/${Uri.encodeComponent(caseId)}/excluded-documents',
      );
      return parseExcluded(result is Map ? result['excludedDocuments'] : null);
    } catch (_) {
      // The notice is informational: never block the request on it.
      return [];
    }
  }

  /// Files to name in the notice. Files still being read only matter when the
  /// client chose to share them; PH shares every file.
  List<Json> get unreadable => [
    for (final file in excluded)
      if (file['reason'] != 'PENDING' ||
          !selective ||
          sharedFiles.contains(file['id']))
        file,
  ];

  String reasonText(Object? reason) => switch (reason) {
    'CORRUPTED' => t('damaged', '손상됨'),
    'UNSUPPORTED' => t('unsupported file type', '지원되지 않는 파일 형식'),
    'PENDING' => t(
      'still being read, may not be sent',
      '아직 읽는 중, 전송되지 않을 수 있음',
    ),
    // PROCESSING_FAILED, and anything newer than this build knows about.
    _ => t(
      "We couldn't process this file. Try again or upload it again from Documents.",
      '이 파일을 처리하지 못했습니다. 서류 탭에서 다시 시도하거나 파일을 다시 올려 주세요.',
    ),
  };

  /// The file list scrolls past this height so the notice never covers the
  /// whole screen on a small phone.
  double noticeListHeight(BuildContext context) =>
      math.min(200, MediaQuery.sizeOf(context).height * 0.4);

  void syncNotice() {
    final files = unreadable;
    final key = files.map((f) => '${f['id']}:${f['reason']}').join('|');
    if (key == noticeKey) return;
    noticeKey = key;
    final m = messenger;
    if (m == null || !mounted) return;
    if (notice != null) {
      notice = null;
      m.hideCurrentSnackBar();
    }
    if (files.isEmpty) return;
    final pendingOnly = files.every((f) => f['reason'] == 'PENDING');
    final repo = widget.documents;
    final controller = m.showSnackBar(
      SnackBar(
        key: const Key('unreadable-files-notice'),
        persist: true,
        showCloseIcon: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pendingOnly
                  ? t(
                      'Some of your selected documents are still being read and may not be sent to the lawyer.',
                      '선택한 일부 서류를 아직 읽는 중이어서 변호사에게 전송되지 않을 수 있습니다.',
                    )
                  : t(
                      'Some of your uploaded documents cannot be read and will not be sent to the lawyer. Please upload a supported file format or replace the affected documents if you want the lawyer to review them.',
                      '업로드한 일부 서류를 읽을 수 없어 변호사에게 전송되지 않습니다. 변호사가 검토하기를 원하시면 지원되는 파일 형식으로 올리거나 해당 서류를 교체해 주세요.',
                    ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: noticeListHeight(context)),
              child: Scrollbar(
                child: SingleChildScrollView(
                  key: const Key('unreadable-files-list'),
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final file in files)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${file['name']} — ${reasonText(file['reason'])}',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        action: repo == null || selected == null
            ? null
            : SnackBarAction(
                label: t('Open Documents', '서류 보기'),
                onPressed: () => unawaited(openDocuments(repo, selected!)),
              ),
      ),
    );
    setState(() => notice = controller);
    controller.closed.then((_) {
      if (mounted && identical(notice, controller)) {
        setState(() => notice = null);
      }
    });
  }

  Future<void> openDocuments(DocumentsRepository repo, String caseId) async {
    // Leaving for Documents is not a dismissal: show the notice again on return
    // if files are still affected.
    noticeKey = '';
    notice = null;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CaseDocuments(
          caseId: caseId,
          repository: repo,
          inCaseWorkspace: true,
        ),
      ),
    );
    if (!mounted || id != null || caseId != selected) return;
    try {
      final next = selective
          ? parseExcluded(
              (await widget.request(
                    'GET',
                    '/client/cases/${Uri.encodeComponent(caseId)}/consultation-preview',
                  )
                  as Json)['excludedDocuments'],
            )
          : await excludedForPh(caseId);
      if (!mounted || id != null || caseId != selected) return;
      setState(() => excluded = next);
    } catch (_) {
      // Keep the last known list.
    }
    syncNotice();
  }

  Future<void> previewFile(
    DocumentsRepository repo,
    String caseId,
    Json file,
  ) async {
    if (openingOriginal || busy) return;
    setState(() => openingOriginal = true);
    try {
      await showCaseOriginal(
        context,
        repo,
        caseId,
        file['id'] as String,
        file['name'] as String,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(t('Could not open this file.', '이 파일을 열 수 없습니다.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => openingOriginal = false);
    }
  }

  bool shareConversation = false;
  bool get selective => widget.tenant == 'UK' || widget.tenant == 'KR';
  List<String> get conflictNames => names.text
      .split('\n')
      .map((n) => n.trim())
      .where((n) => n.isNotEmpty)
      .toList();
  String? selected, error;
  String? id;
  bool busy = false, ready = false;
  bool savingApproval = false;
  final chosen = <String>{};
  final approvalChosen = <String>{};
  UpfrontApproval? upfront;
  ConsultationConsentScope? scope;
  ({String key, Json body})? pendingConsent;
  int scopeRequest = 0;
  String? seededGeneration;
  int? sessionGeneration;
  bool scopeLoading = false, selectionChanged = false;
  bool scopedCreateAdvertised = false;
  bool reloadConsentOnResume = false;
  String? scopeError;
  Timer? scopeExpiry;
  bool get locked => busy || pendingConsent != null;
  bool get tracksScopedConsent =>
      scopedCreateAdvertised || upfront != null || consentState != null;
  Json? get consentState =>
      kr ? (detail?['approvalConsentState'] as Json?) : null;
  String? get renewalGeneration =>
      consentState?['mode'] == 'SCOPED_V1' && consentState?['status'] == 'STALE'
      ? (consentState?['generationId'] as String?)
      : null;
  String? get lawyerId =>
      (id == null ? widget.lawyer : detail?['requestedLawyer'])?['id']
          as String?;
  bool get kr => widget.tenant == 'KR';
  String t(String en, String ko) => label(context, en, ko);
  String get base => '/client/lawyer-requests';
  String get item => '$base/${Uri.encodeComponent(id!)}';
  @override
  void initState() {
    super.initState();
    id = widget.requestId;
    selected = widget.caseId;
    WidgetsBinding.instance.addObserver(this);
    evidencePoll = Timer.periodic(const Duration(seconds: 10), (_) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      // With live events a new message arrives as an event; poll every 30s as a fallback.
      if (liveSocket?.connected == true && ++pollTicks % 3 != 0) return;
      if ((lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
          ModalRoute.of(context)?.isCurrent == true &&
          !evidenceRefreshing) {
        unawaited(refreshEvidence());
      }
    });
    load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    messenger = ScaffoldMessenger.maybeOf(context);
    final socket = LiveUpdates.maybeOf(context);
    if (!identical(socket, liveSocket)) {
      liveEvents?.cancel();
      liveSocket = socket;
      liveEvents = socket?.events.listen(onLive);
    }
  }

  /// A change to this request, or a message in its thread, refreshes the page now.
  void onLive(LiveEvent event) {
    if (id == null || event.data['requestId'] != id) return;
    if (event.name == 'engagement:message' && evidenceSharing) {
      unawaited(refreshEvidence());
    } else if (event.name == 'engagement:message' ||
        event.name == 'client-request:updated') {
      if (!busy) unawaited(load());
    }
  }

  @override
  void dispose() {
    final m = messenger;
    if (notice != null && m != null) {
      notice = null;
      // The messenger outlives this page; don't leave the notice behind.
      scheduleMicrotask(() {
        if (m.mounted) m.hideCurrentSnackBar();
      });
    }
    WidgetsBinding.instance.removeObserver(this);
    evidencePoll?.cancel();
    liveEvents?.cancel();
    scopeExpiry?.cancel();
    note.dispose();
    names.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> run(
    Future<void> Function() fn, {
    bool approvalSave = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      savingApproval = approvalSave;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        setState(() {
          final unconfirmedSave =
              approvalSave &&
              ready &&
              consent != null &&
              (e is! ApiException || e.statusCode == 0 || e.statusCode >= 500);
          error = unconfirmedSave
              ? t(
                  'Could not confirm that consent was saved. Try again.',
                  '동의 저장을 확인하지 못했습니다. 다시 시도해 주세요.',
                )
              : e is ApiException
              ? e.message
              : t(
                  'Could not update this request. Try again.',
                  '요청을 처리하지 못했습니다. 다시 시도해 주세요.',
                );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          savingApproval = false;
        });
        if (reloadConsentOnResume) {
          reloadConsentOnResume = false;
          if (tracksScopedConsent && pendingConsent == null) unawaited(load());
        }
      }
    }
  }

  Future<void> load() => run(fetch);

  void resetScope() {
    scopeRequest++;
    scopeExpiry?.cancel();
    scope = null;
    scopeLoading = false;
    scopeError = null;
    approvalChosen.clear();
  }

  Json get selection => {
    'summaryVersion': preview!['summaryVersion'],
    'sharedDocumentIds': sharedFiles.toList()..sort(),
    'shareConversation': shareConversation,
  };

  void changeSelection(VoidCallback change) {
    setState(() {
      change();
      if (upfront != null) resetScope();
    });
    syncNotice();
    if (upfront != null) unawaited(refreshScope());
  }

  Future<void> refreshScope() async {
    final approval = upfront;
    if (approval == null || preview == null || selected == null) return;
    final request = ++scopeRequest;
    final input = selection;
    setState(() {
      scopeError = null;
      scopeLoading = true;
    });
    try {
      final result = ConsultationConsentScope.fromJson(
        await widget.request(
              'POST',
              '/client/cases/${Uri.encodeComponent(selected!)}/consultation-consent-scope',
              body: {
                'lawyerId': lawyerId,
                ...input,
                'consentVersion': approval.consentVersion,
                'sharingVersion': approval.sharingVersion,
                if (id != null) 'requestId': id,
              },
            )
            as Json,
      );
      if (!mounted || request != scopeRequest) return;
      final ids = result.documents.map((doc) => doc['id']).toSet();
      if (result.lawyerId != lawyerId ||
          result.lawyerName != profile?['name'] ||
          result.shareConversation != input['shareConversation'] ||
          ids.length != result.documents.length ||
          ids.length != sharedFiles.length ||
          !ids.containsAll(sharedFiles) ||
          !result.current) {
        throw const FormatException('Current scope could not be verified');
      }
      setState(() => scope = result);
      scopeExpiry?.cancel();
      scopeExpiry = Timer(result.expiresAt.difference(DateTime.now()), () {
        if (!mounted || pendingConsent != null) return;
        setState(() {
          resetScope();
          scopeError = 'CONSULTATION_SCOPE_STALE';
        });
      });
    } catch (e) {
      if (mounted && request == scopeRequest) {
        setState(() => scopeError = e is ApiException ? e.code ?? '' : '');
      }
    } finally {
      if (mounted && request == scopeRequest) {
        setState(() => scopeLoading = false);
      }
    }
  }

  Future<Json> fetchPreview() async {
    final current =
        await widget.request(
              'GET',
              '/client/cases/${Uri.encodeComponent(selected!)}/consultation-preview',
            )
            as Json;
    if (current['summary'] is! String ||
        current['summaryVersion'] is! String ||
        (current['summaryVersion'] as String).isEmpty ||
        (kr &&
            (current['requestSummary'] is! String ||
                current['caseAreas'] is! List)) ||
        current['documents'] is! List) {
      throw const FormatException('Incomplete consultation preview');
    }
    // A missing field (older API) means nothing is excluded.
    excluded = parseExcluded(current['excludedDocuments']);
    final ids = (current['documents'] as List)
        .whereType<Map>()
        .map((doc) => doc['id'])
        .toSet();
    final removed = sharedFiles.difference(ids.cast<String>());
    if (removed.isNotEmpty) selectionChanged = true;
    sharedFiles.removeWhere((id) => !ids.contains(id));
    return current;
  }

  Future<void> fetch() async {
    evidenceRequest++;
    evidenceInFlight = false;
    evidenceRefreshing = false;
    evidenceFresh = false;
    chosen.clear();
    resetScope();
    upfront = null;
    preview = null;
    excluded = [];
    ready = false;
    evidenceSharing = false;
    eligibility = null;
    consent = null;
    profile = null;
    if (id != null) {
      detail = await widget.request('GET', item) as Json;
      if (kr &&
          detail!['workflow'] == 'KR_DIRECT' &&
          detail!['status'] == 'CLAIMED' &&
          (renewalGeneration != null ||
              (consentState == null && detail!['approvalConsented'] != true))) {
        final generation = renewalGeneration;
        if (generation != null) {
          selected = detail!['caseId'] as String;
          if (seededGeneration != generation) {
            sharedFiles
              ..clear()
              ..addAll(
                (consentState!['sharedDocumentIds'] as List).cast<String>(),
              );
            shareConversation = consentState!['shareConversation'] as bool;
            seededGeneration = generation;
          }
          preview = await fetchPreview();
        }
        consent =
            await widget.request(
                  'GET',
                  '$base/consent?direct=true'
                      '${generation != null || detail!['selectiveSharing'] == true ? '&selective=true' : ''}'
                      '${generation == null ? '' : '&requestId=${Uri.encodeQueryComponent(id!)}'}',
                )
                as Json;
        final lawyer = detail!['requestedLawyer']?['id'];
        if (lawyer != null) {
          profile =
              await widget.request(
                    'GET',
                    '/client/lawyers/${Uri.encodeComponent(lawyer)}',
                  )
                  as Json;
        }
        if (generation != null) {
          upfront = UpfrontApproval.fromJson(
            consent!['upfrontApproval'] as Json,
          );
        }
      }
      if (detail!['status'] == 'ENGAGED' ||
          (detail!['status'] == 'CLOSED' && detail!['engagedAt'] != null)) {
        final page = await widget.request('GET', '$item/messages?limit=100');
        messages = (page['data'] as List).cast<Json>();
        evidenceSharing = page['evidenceSharing'] == true;
        evidenceFresh = true;
        evidenceVersion++;
        if ((page['unread'] as num? ?? 0) > 0) {
          await widget.request('POST', '$item/messages/read', body: {});
        }
      }
    } else {
      cases = (await widget.request('GET', '/client/cases') as List)
          .cast<Json>();
      if (!cases.any((c) => c['id'] == selected)) {
        if (widget.caseId != null) {
          throw StateError('Selected case unavailable');
        }
        selected = cases.firstOrNull?['id'];
      }
      if (selected != null) {
        eligibility =
            await widget.request(
                  'GET',
                  '$base/eligibility?caseId=${Uri.encodeQueryComponent(selected!)}',
                )
                as Json;
        if (eligibility!['eligible'] == true) {
          if (selective) {
            preview = await fetchPreview();
          } else {
            excluded = await excludedForPh(selected!);
          }
          consent =
              await widget.request(
                    'GET',
                    '$base/consent?direct=true${selective ? '&selective=true' : ''}',
                  )
                  as Json;
          if (kr) {
            profile =
                await widget.request(
                      'GET',
                      '/client/lawyers/${Uri.encodeComponent(widget.lawyer!['id'])}',
                    )
                    as Json;
            if (consent!.containsKey('upfrontApproval')) {
              scopedCreateAdvertised = true;
              upfront = UpfrontApproval.fromJson(
                consent!['upfrontApproval'] as Json,
              );
            } else if (scopedCreateAdvertised) {
              throw const FormatException('Scoped consent is unavailable');
            }
          }
        }
      }
    }
    if (mounted) {
      setState(() => ready = true);
      syncNotice();
      if (upfront != null) unawaited(refreshScope());
    }
  }

  List<Json> get permissions =>
      (consent?[id == null ? 'permissions' : 'approvalPermissions'] as List? ??
              [])
          .cast<Json>();
  bool get agreed {
    if (consent?['version'] is! String ||
        (id == null && selective && preview == null)) {
      return false;
    }
    if (!kr) return chosen.contains('consent');
    final approval = upfront;
    if (approval != null) {
      if (scope?.current != true ||
          profile?['id'] != lawyerId ||
          EvidenceScope.of(context)?.session.signedIn != true ||
          !approval.permissions.every(
            (row) => approvalChosen.contains(row['purpose']),
          )) {
        return false;
      }
      if (renewalGeneration != null) {
        return (profile?['registrationNumber'] as String? ?? '').isNotEmpty;
      }
    }
    return consent!['workflow'] == 'KR_DIRECT' &&
        consent!['sharingVersion'] is String &&
        (profile?['registrationNumber'] as String? ?? '').isNotEmpty &&
        permissions.isNotEmpty &&
        permissions.every((p) => chosen.contains(p['purpose']));
  }

  Future<void> saveScoped(UpfrontApproval approval) async {
    final session = EvidenceScope.of(context)!.session;
    if (pendingConsent != null &&
        (!session.signedIn || session.generation != sessionGeneration)) {
      pendingConsent = null;
      await fetch();
      return;
    }
    if (pendingConsent == null) {
      if (!agreed) return;
      sessionGeneration = session.generation;
      pendingConsent = (
        key: const Uuid().v4(),
        body: {
          'lawyerId': lawyerId,
          ...selection,
          'approvalConsent': approval.envelope(scope!.token),
          if (id == null) ...{
            'caseId': selected,
            'consentVersion': approval.consentVersion,
            'consentAccepted': true,
            'note': '',
            'sharing': {
              'version': consent!['sharingVersion'],
              'purposes': permissions.map((p) => p['purpose']).toList(),
              'names': conflictNames,
            },
          } else
            'expectedGenerationId': renewalGeneration,
        },
      );
    }
    final attempt = pendingConsent!;
    final currentId = id;
    try {
      final Json response;
      if (currentId == null) {
        response =
            await session.requestWithKey(
                  'POST',
                  base,
                  body: attempt.body,
                  idempotencyKey: attempt.key,
                )
                as Json;
      } else {
        response =
            await widget.request(
                  'POST',
                  '$item/approval-consents',
                  body: attempt.body,
                )
                as Json;
      }
      final returnedId = response['id'];
      if (returnedId is! String ||
          returnedId.isEmpty ||
          (currentId != null && returnedId != currentId)) {
        throw const FormatException('Missing consultation receipt');
      }
      pendingConsent = null;
      id = returnedId;
      if (currentId == null) sentToChosen();
    } on ApiException catch (e) {
      if (e.statusCode != 0 && e.statusCode < 500) {
        pendingConsent = null;
        await fetch();
        if (currentId != null &&
            e.statusCode == 404 &&
            detail?['status'] == 'ENGAGED' &&
            consentState?['status'] == 'VALID' &&
            consentState?['generationId'] !=
                attempt.body['expectedGenerationId']) {
          return;
        }
        if (const {
          'CONSULTATION_SCOPE_STALE',
          'CONSENT_VERSION_STALE',
          'SUMMARY_CHANGED',
        }.contains(e.code)) {
          if (mounted) {
            setState(
              () => error = t(
                'Sharing details changed. Review them and confirm your choices again.',
                '공유 정보가 변경되었습니다. 다시 확인하고 동의해 주세요.',
              ),
            );
          }
          return;
        }
      }
      rethrow;
    }
    await fetch();
  }

  /// The case went to a lawyer: a lawyer chosen first for it is no longer waiting.
  void sentToChosen() {
    final caseId = selected;
    if (caseId != null && mounted) {
      ChosenLawyerScope.read(context)?.forget(caseId);
    }
  }

  /// No case yet: keep this lawyer for the next new case, which then offers to send it to them
  /// (Find a lawyer first, chosen_lawyer.dart).
  List<Widget> startCaseFirst() {
    final lawyers = ChosenLawyerScope.read(context);
    final lawyer = ChosenLawyer.from(widget.lawyer);
    final router = GoRouter.maybeOf(context);
    if (lawyers == null || lawyer == null || router == null) {
      return [Text(t('Create a case first.', '먼저 사건을 생성하세요.'))];
    }
    return [
      Text(
        t(
          'You don’t have a case yet. Tell us about it, and once it has what a lawyer needs, we’ll offer to send it to ${lawyer.name}.',
          '아직 사건이 없습니다. 사건을 알려 주시면, 변호사가 필요한 내용이 갖춰졌을 때 ${lawyer.name} 변호사님께 보내도록 안내해 드립니다.',
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const Key('choose-lawyer-first'),
        onPressed: () {
          lawyers.choose(lawyer);
          router.go(kr ? '/cases/new?mode=form' : '/cases/new');
        },
        child: Text(
          t('Choose this lawyer and start a case', '이 변호사 선택하고 사건 시작'),
        ),
      ),
    ];
  }

  Future<void> save() => run(() async {
    final approval = upfront;
    if (approval != null) {
      await saveScoped(approval);
      return;
    }
    if (!agreed) return;
    try {
      if (id == null) {
        final created = await widget.request(
          'POST',
          base,
          body: {
            'lawyerId': widget.lawyer!['id'],
            'caseId': selected,
            'consentVersion': consent!['version'],
            'consentAccepted': true,
            if (selective) ...{
              'summaryVersion': preview!['summaryVersion'],
              'sharedDocumentIds': sharedFiles.toList(),
              'shareConversation': shareConversation,
              if (!kr) 'conflictNames': conflictNames,
            },
            'note': kr ? '' : note.text.trim(),
            if (kr)
              'sharing': {
                'version': consent!['sharingVersion'],
                'purposes': permissions.map((p) => p['purpose']).toList(),
                'names': conflictNames,
              },
          },
        );
        id = created['id'];
        sentToChosen();
      } else {
        await widget.request(
          'POST',
          '$item/approval-consents',
          body: {
            'lawyerId': profile!['id'],
            'version': consent!['sharingVersion'],
            'purposes': permissions.map((p) => p['purpose']).toList(),
          },
        );
      }
    } on ApiException catch (e) {
      if (e.code == 'SUMMARY_CHANGED') {
        await fetch();
        if (mounted) {
          setState(
            () => error = t(
              'Your summary changed. Review it and confirm your choices again.',
              '사건 요약이 변경되었습니다. 다시 읽고 동의해 주세요.',
            ),
          );
        }
        return;
      }
      if (e.code == 'CONSENT_VERSION_STALE') await fetch();
      rethrow;
    }
    await fetch();
  }, approvalSave: id != null);
  Future<void> change(
    String action,
    String title, {
    bool reason = false,
  }) async {
    String input = '';
    final ending = action == 'end';
    final colors = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: reason
            ? TextField(
                maxLength: 1000,
                onChanged: (v) => input = v,
                decoration: InputDecoration(labelText: t('Reason', '사유')),
              )
            : null,
        actions: [
          TextButton(
            autofocus: ending,
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            style: ending
                ? FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              ending ? t('End engagement', '상담 종료') : t('Confirm', '확인'),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (reason && input.trim().isEmpty) {
      setState(() => error = t('Enter a reason.', '사유를 입력하세요.'));
      return;
    }
    await run(() async {
      await widget.request(
        'POST',
        '$item/$action',
        body: {if (reason) 'reason': input.trim()},
      );
      await fetch();
    });
  }

  String messageText(Json row) {
    final document = row['document'];
    final body = row['body'];
    final lines = [
      if (body is String && body.isNotEmpty) body,
      if (document is Map) document['filename'] ?? document['name'],
    ].whereType<String>().where((s) => s.isNotEmpty);
    return lines.isEmpty
        ? t('Message unavailable', '메시지를 볼 수 없습니다')
        : lines.join('\n');
  }

  Widget checkbox(String key, String title, {bool approval = false}) =>
      CheckboxListTile(
        key: ValueKey(
          approval ? 'permission-approval-$key' : 'permission-$key',
        ),
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        value: (approval ? approvalChosen : chosen).contains(key),
        onChanged: locked || (approval && scope?.current != true)
            ? null
            : (v) => setState(() {
                final set = approval ? approvalChosen : chosen;
                if (v == true) {
                  set.add(key);
                } else {
                  set.remove(key);
                }
              }),
      );
  List<Widget> choices() => [
    if (consent?['consentText'] != null) Text(consent!['consentText']),
    if ((consent?['referralDisclosure'] ?? '') != '')
      Text(consent!['referralDisclosure']),
    if (kr) ...[
      Text(
        '${profile?['name'] ?? ''} · ${profile?['firmName'] ?? '개인 사무소'} · ${profile?['registrationNumber'] ?? ''}',
      ),
      for (final p in permissions.where((_) => renewalGeneration == null))
        checkbox(p['purpose'], '${profile?['name'] ?? ''} 변호사에게 ${p['text']}'),
    ] else
      checkbox('consent', t('I agree to share my case this way.', '동의합니다.')),
    if (upfront != null) ...[
      const SizedBox(height: 12),
      Text(
        t('Sharing after approval', '승인 후 공유'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (selectionChanged)
        Text(
          t(
            'Some previously selected files are no longer available. Review the remaining files.',
            '이전에 선택한 일부 파일을 사용할 수 없습니다. 남은 파일을 확인해 주세요.',
          ),
        ),
      if (scopeLoading) const LinearProgressIndicator(),
      if (scopeError != null) ...[
        Text(
          t(
            'Could not verify what will be shared. Review the current case and try again.',
            '공유할 정보를 확인할 수 없습니다. 현재 사건을 검토하고 다시 시도해 주세요.',
          ),
        ),
        TextButton(
          onPressed: locked ? null : load,
          child: Text(t('Refresh sharing details', '공유 정보 새로고침')),
        ),
      ],
      if (scope case final current?) ...[
        SelectableText(current.summary),
        for (final document in current.documents)
          Text(document['name'] as String),
        if (current.shareConversation)
          Text(t('Includes the AI conversation', 'AI 대화 포함')),
      ],
      for (final permission in upfront!.permissions)
        checkbox(
          permission['purpose'],
          '${profile?['name'] ?? ''} 변호사에게 ${permission['text']}',
          approval: true,
        ),
    ],
    if (id != null)
      Align(alignment: AlignmentDirectional.centerStart, child: submitButton())
    else
      submitButton(),
  ];

  /// The lawyer being asked, with their first-consultation fee in a bubble beside them.
  Widget requestedLawyer() {
    final b = Brand.of(context);
    final lawyer = widget.lawyer;
    final name = '${lawyer?['name'] ?? ''}';
    final fee = lawyer?['firstConsultationFee'];
    final feeText = fee is! Map
        ? null
        : fee['amountMinor'] == 0
        ? t('Free first consultation', '첫 상담 무료')
        : '${t('First consultation', '첫 상담')} · ${moneyText(context, fee)}';
    return Container(
      key: const Key('request-lawyer'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: b.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: b.inverse,
                child: Text(
                  initialsOf(name),
                  style: TextStyle(
                    color: b.onInverse,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: display(19).copyWith(color: b.text)),
                    if (lawyer?['firmName'] is String)
                      Text(
                        lawyer!['firmName'] as String,
                        style: TextStyle(fontSize: 12.5, color: b.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (feeText != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('request-fees'),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: b.accent.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                '$feeText. ${t('Agree any further fees with them directly.', '추가 비용은 변호사와 직접 정하세요.')}',
                style: TextStyle(fontSize: 12.5, height: 1.4, color: b.text),
              ),
            ),
          ],
        ],
      ),
    );
  }

  FilledButton submitButton() => FilledButton(
    key: const Key('submit-consultation'),
    onPressed: agreed && !locked ? save : null,
    child: Text(
      id == null
          ? t('Send request', '상담 요청 보내기')
          : savingApproval
          ? t('Saving…', '저장 중…')
          : t('Save consent', '동의 저장'),
    ),
  );
  List<Widget> fileChoices() {
    final files =
        (preview?['documents'] as List?)?.cast<Json>() ?? const <Json>[];
    final fileIds = files.map((file) => file['id'] as String).toSet();
    final selectedCount = fileIds.intersection(sharedFiles).length;
    final allSelected = fileIds.isNotEmpty && selectedCount == fileIds.length;
    final documentRepository = widget.documents;
    final caseId = selected;
    return [
      const SizedBox(height: 12),
      Text(
        t('Files · Available after approval', '파일 · 승인 후 열람'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (files.isEmpty)
        Text(
          t(
            'There are no eligible files in this case.',
            '공유할 수 있는 사건 파일이 없습니다.',
          ),
        ),
      if (files.isNotEmpty)
        CheckboxListTile(
          key: const Key('select-all-files'),
          contentPadding: EdgeInsets.zero,
          title: Text(t('Select all files', '파일 모두 선택')),
          tristate: true,
          value: allSelected ? true : (selectedCount > 0 ? null : false),
          onChanged: locked
              ? null
              : (_) => changeSelection(() {
                  sharedFiles.clear();
                  if (!allSelected) sharedFiles.addAll(fileIds);
                }),
        ),
      for (final doc in files)
        Padding(
          key: ValueKey('share-box-${doc['id']}'),
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: sharedFiles.contains(doc['id'])
                ? Brand.of(context).accent.withValues(alpha: .08)
                : Brand.of(context).panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: sharedFiles.contains(doc['id'])
                    ? Brand.of(context).accent
                    : Brand.of(context).line,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.only(left: 8, right: 4),
              child: Row(
                children: [
                  Expanded(
                    child: CheckboxListTile(
                      key: ValueKey('share-file-${doc['id']}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(doc['name'] as String),
                      value: sharedFiles.contains(doc['id']),
                      onChanged: locked
                          ? null
                          : (v) => changeSelection(() {
                              if (v == true) {
                                sharedFiles.add(doc['id'] as String);
                              } else {
                                sharedFiles.remove(doc['id']);
                              }
                            }),
                    ),
                  ),
                  if (documentRepository != null && caseId != null)
                    TextButton(
                      key: ValueKey('preview-file-${doc['id']}'),
                      onPressed: busy || openingOriginal
                          ? null
                          : () => previewFile(documentRepository, caseId, doc),
                      child: Text(t('Preview', '미리보기')),
                    ),
                ],
              ),
            ),
          ),
        ),
      CheckboxListTile(
        key: const Key('share-conversation'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          t('Include my AI conversation after approval', '승인 후 AI 대화도 공유'),
        ),
        subtitle: Text(
          t(
            'Leave unchecked to keep the conversation private.',
            '선택하지 않으면 대화는 비공개로 유지됩니다.',
          ),
        ),
        value: shareConversation,
        onChanged: locked
            ? null
            : (v) => changeSelection(() => shareConversation = v == true),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final status = detail?['status'];
    final colors = Theme.of(context).colorScheme;
    final repo = EvidenceScope.of(context);
    final access = EvidenceAccess(evidenceSharing, detail);
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        // The notice floats over the end of the form until dismissed; leave
        // room so Send can still be scrolled above it.
        padding: EdgeInsets.fromLTRB(20, 20, 20, notice == null ? 20 : 360),
        children: [
          Text(
            id == null
                ? t('REQUEST A LAWYER', '변호사 요청')
                : t('YOUR REQUEST', '내 요청'),
            style: eyebrowStyle(context),
          ),
          const SizedBox(height: 4),
          Text(
            id != null && ['REQUESTED', 'ROUTED', 'CLAIMED'].contains(status)
                ? t('Request sent', '요청을 보냈습니다')
                : t('Consultation request', '상담 요청'),
            style: display(30).copyWith(color: Brand.of(context).text),
          ),
          const SizedBox(height: 16),
          if (error != null) ...[
            Text(error!),
            TextButton(
              onPressed: busy
                  ? null
                  : pendingConsent == null
                  ? load
                  : save,
              child: Text(t('Retry', '다시 시도')),
            ),
          ],
          if (busy) const LinearProgressIndicator(),
          if (ready && id == null) ...[
            requestedLawyer(),
            const SizedBox(height: 14),
            if (cases.isEmpty)
              ...startCaseFirst()
            else
              DropdownButtonFormField<String>(
                initialValue: selected,
                isExpanded: true,
                items: [
                  for (final c in cases)
                    DropdownMenuItem(
                      value: c['id'] as String,
                      child: Text(
                        c['title'] ?? '',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: locked || widget.caseId != null
                    ? null
                    : (v) {
                        selected = v;
                        sharedFiles.clear();
                        selectionChanged = false;
                        scopedCreateAdvertised = false;
                        shareConversation = false;
                        names.clear();
                        note.clear();
                        load();
                      },
                decoration: InputDecoration(labelText: t('Case', '사건')),
              ),
            if (eligibility?['eligible'] == true) ...[
              Text(
                t('What your lawyer sees, and when', '변호사가 볼 수 있는 정보와 시점'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (selective && preview != null) ...[
                if (kr) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.send_outlined),
                    title: Text(
                      t(
                        'Request brief · Shared when you send',
                        '요청 개요 · 요청을 보내면 공유',
                      ),
                    ),
                    subtitle: SelectableText(
                      preview!['requestSummary'] as String,
                    ),
                  ),
                  if ((preview!['caseAreas'] as List).isNotEmpty)
                    Text(
                      (preview!['caseAreas'] as List).cast<String>().join(
                        ' · ',
                      ),
                    ),
                ],
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    kr ? Icons.folder_outlined : Icons.send_outlined,
                  ),
                  title: Text(
                    kr
                        ? t(
                            'Case summary · Available after approval',
                            '사건 요약 · 승인 후 열람',
                          )
                        : t(
                            'Case summary · Shared when you send',
                            '사건 요약 · 요청을 보내면 공유',
                          ),
                  ),
                  subtitle: SelectableText(preview!['summary'] as String),
                ),
                TextField(
                  controller: names,
                  enabled: !locked,
                  onChanged: upfront == null
                      ? null
                      : (_) => setState(chosen.clear),
                  maxLines: 3,
                  maxLength: 2400,
                  decoration: InputDecoration(
                    labelText: t(
                      'Names for the conflict check (optional, one per line)',
                      '이해충돌 확인용 이름 (선택 사항, 한 줄에 한 명)',
                    ),
                  ),
                ),
                ...fileChoices(),
              ],
              if (!kr)
                TextField(
                  controller: note,
                  maxLength: 1000,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: t('Note for your lawyer (optional)', '메모 (선택)'),
                    helperText: widget.tenant == 'UK'
                        ? t(
                            'Your chosen lawyer will receive this note after approval.',
                            '승인 후 선택한 변호사에게 이 메모가 전달됩니다.',
                          )
                        : null,
                    helperMaxLines: 2,
                  ),
                ),
              ...choices(),
            ] else if (eligibility != null) ...[
              Text(
                t(
                  'This case is currently ineligible for a new request.',
                  '이 사건은 현재 새로운 상담 요청을 보낼 수 없습니다.',
                ),
              ),
              if (eligibility?['openRequestId'] != null)
                TextButton(
                  onPressed: () {
                    id = eligibility!['openRequestId'];
                    load();
                  },
                  child: Text(t('Open existing request', '기존 요청 열기')),
                ),
            ],
          ],
          if (ready && id != null) ...[
            Text(
              '${detail?['requestedLawyer']?['name'] ?? detail?['lawyer']?['name'] ?? ''}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('${status ?? ''}'),
            if (renewalGeneration != null && upfront != null) ...[
              Text(
                t(
                  'Review sharing again before your lawyer can approve.',
                  '변호사가 승인하기 전에 공유 정보를 다시 확인해 주세요.',
                ),
              ),
              ...fileChoices(),
            ],
            if (consent != null) ...choices(),
            if (kr &&
                detail?['workflow'] == 'KR_DIRECT' &&
                (status == 'CLAIMED' || status == 'ENGAGED') &&
                (consentState == null
                    ? (detail?['approvalConsented'] == true)
                    : consentState?['status'] == 'VALID'))
              Semantics(
                liveRegion: true,
                child: Text(t('Consent saved', '동의가 저장되었습니다')),
              ),
            if (['REQUESTED', 'ROUTED', 'CLAIMED'].contains(status))
              TextButton(
                onPressed: locked
                    ? null
                    : () => change(
                        'withdraw',
                        t('Withdraw this request?', '요청을 철회할까요?'),
                      ),
                child: Text(t('Withdraw request', '요청 철회')),
              ),
            if (status == 'ENGAGED' ||
                (status == 'CLOSED' && detail?['engagedAt'] != null)) ...[
              if (repo != null && access.enabled)
                ConsultationEvidence(
                  path: item,
                  request: widget.request,
                  access: access,
                  refresh: load,
                  refreshEvidence: () => refreshEvidence(suspendActions: true),
                  revision: evidenceVersion,
                  fresh: evidenceFresh,
                  actionsReady: !evidenceRefreshing,
                  repo: repo,
                ),
              for (final m in messages) ...[
                if (m['attachment'] is Map)
                  EvidenceFileCard(
                    key: ValueKey(m['id'] ?? m['attachment']['shareId']),
                    file: SharedFile.fromJson(m['attachment']),
                    path: item,
                    read: access.enabled && evidenceFresh,
                    actionsReady: !evidenceRefreshing,
                    onAccessLost: () => refreshEvidence(suspendActions: true),
                    repo: repo,
                  ),
                if (m['attachment'] is! Map ||
                    (m['body'] as String? ?? '').isNotEmpty)
                  ListTile(
                    title: Text(messageText(m)),
                    subtitle: Text(m['createdAt'] ?? ''),
                  ),
              ],
              if (status == 'ENGAGED') ...[
                TextField(
                  controller: message,
                  maxLength: 4000,
                  decoration: InputDecoration(
                    labelText: t('Message your lawyer', '변호사에게 메시지'),
                  ),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          final value = message.text.trim();
                          if (value.isEmpty) return;
                          await widget.request(
                            'POST',
                            '$item/messages',
                            body: {'body': value},
                          );
                          message.clear();
                          await fetch();
                        }),
                  child: Text(t('Send message', '메시지 보내기')),
                ),
                if (detail?['completion']?['requestedAt'] != null &&
                    detail?['completion']?['declinedAt'] == null) ...[
                  Text('${detail?['completion']?['note'] ?? ''}'),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => change(
                            'completion/confirm',
                            t('Confirm completion?', '완료를 확인할까요?'),
                          ),
                    child: Text(t('Confirm completion', '완료 확인')),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => change(
                            'completion/decline',
                            t('Request further work', '추가 작업 요청'),
                            reason: true,
                          ),
                    child: Text(t('Request further work', '추가 작업 요청')),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.error,
                        side: BorderSide(
                          color: busy
                              ? Theme.of(context).disabledColor
                              : colors.error,
                        ),
                      ),
                      onPressed: busy
                          ? null
                          : () => change(
                              'end',
                              t('End this engagement?', '상담을 종료할까요?'),
                            ),
                      child: Text(t('End engagement', '상담 종료')),
                    ),
                  ),
                ),
              ],
            ],
            TextButton(
              onPressed: busy
                  ? null
                  : pendingConsent == null
                  ? load
                  : save,
              child: Text(t('Refresh', '새로고침')),
            ),
          ],
        ],
      ),
    );
  }
}
