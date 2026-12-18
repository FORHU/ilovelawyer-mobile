import 'dart:async';
import '../features/lawyers/evidence.dart';
import '../features/cases/voice_consent.dart';
import '../features/cases/case_followup.dart';
import '../features/lawyers/chosen_lawyer.dart';
import '../features/lawyers/lawyers.dart';
import 'package:file_selector/file_selector.dart';
import 'client_site.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../features/settings/native_settings.dart';
import '../features/session/account_flow_page.dart';
import '../features/session/onboarding_privacy_page.dart';
import '../design_system/theme.dart';
import '../features/cases/case_pages.dart';
import '../features/cases/client_shell.dart';
import '../features/cases/case_repository.dart';
import '../features/cases/case_drafts.dart';
import '../features/cases/create_case.dart';
import '../features/cases/conversation_repository.dart';
import '../features/cases/conversation_page.dart';
import '../features/cases/unsent_text.dart';
import '../features/cases/story_review.dart';
import '../features/cases/story_attachments.dart';
import '../features/documents/case_documents.dart';
import '../features/graph/case_graph_page.dart';
import '../features/graph/graph_repository.dart';
import '../features/landing/landing.dart';
import '../features/session/session_controller.dart';
import '../features/session/session_sign_in_page.dart';
import '../features/notices/approval_alerts.dart';
import '../features/notices/client_notices.dart';
import '../features/support/support_engine.dart';
import '../features/tour/client_tour.dart';
import '../core/app_socket.dart';
import '../features/voice/live_dictation.dart';
import '../features/support/support_page.dart';

class ClientApp extends StatefulWidget {
  const ClientApp({super.key, this.session, this.connectAccount});
  final SessionController? session;
  final bool? connectAccount;
  @override
  State<ClientApp> createState() => _ClientAppState();
}

class _ClientAppState extends State<ClientApp> {
  late final SessionController session;
  late final EvidenceRepository evidence;
  late final GoRouter router;
  late final CaseRepository cases;
  late final ApprovalAlerts approvalAlerts;
  late final TourProgress tours;
  late final ConversationRepository conversations;
  late final DocumentsRepository documents;
  late final GraphRepository graphs;
  late final GraphAvailability graphTabs;

  /// Live events from the API for the signed-in account (null where the app runs without them).
  AppSocket? live;

  IntakeDraft draft = const IntakeDraft();
  String? previousAccount, draftMarket;
  String? replyLanguage;
  bool resumeReview = false;
  final storyAttachments = <String, StoryAttachments>{};
  // What each story said as it was sent, for "Understanding your story…" while it's read.
  final storyTexts = <String, String>{};
  // What each chat box held when its screen closed, unsent.
  final unsentText = UnsentText();
  // New cases left unfinished, kept on the phone per account (Drafts on Cases).
  final caseDrafts = CaseDrafts();
  // A lawyer the client chose before their case existed, kept for that case (Find a lawyer first).
  final chosenLawyers = ChosenLawyers();
  String? queuedCase;
  List<XFile> queuedFiles = const [];

  static const policies = {'/terms', '/privacy', '/refunds'};
  static const accounts = {
    '/signup',
    '/forgot-password',
    '/reset-password',
    '/verify-email',
    '/update-required-password',
  };
  String pageMarket(Uri uri) {
    final market = uri.queryParameters['market'];
    return {'KR', 'PH', 'UK'}.contains(market)
        ? market!
        : session.tenantCode ?? draftMarket ?? 'KR';
  }

  Future<void> openAccount(String tenant, Uri target) async {
    final path = target.path == '/login'
        ? (target.queryParameters['tab'] == 'signup' ? '/signup' : '/signin')
        : target.path;
    if (!accounts.contains(path) &&
        !policies.contains(path) &&
        path != '/signin') {
      throw StateError('Unknown account destination');
    }
    draftMarket = tenant;
    final args = {...target.queryParameters, 'market': tenant};
    if (target.queryParameters['flow'] == 'start') args['next'] = '/cases/new';
    await router.push<void>(Uri(path: path, queryParameters: args).toString());
  }

  /// The Terms at sign-up, to be read to the end; true when the client agreed there.
  Future<bool> reviewTerms(String tenant) async {
    draftMarket = tenant;
    final agreed = await router.push<bool>(
      Uri(
        path: '/terms',
        queryParameters: {'market': tenant, 'agree': '1'},
      ).toString(),
    );
    return agreed == true;
  }

  /// Where a sign-in first lands: the new-client flow's step 2, which goes on to [next] for a
  /// client who already has a case (OnboardingPrivacyPage).
  static const onboardingPath = '/start/privacy';

  Future<bool> openDestination(Uri target) async {
    if (target.hasScheme || target.hasAuthority || target.hasFragment) {
      return false;
    }
    final path = target.path;
    if (path == '/contact' || path == '/help') {
      await router.push<void>(target.toString());
      return true;
    }
    final tenant = pageMarket(target);
    if (accounts.contains(path) ||
        policies.contains(path) ||
        path == '/login' ||
        path == '/signin') {
      await openAccount(tenant, target);
      return true;
    }
    if (session.signedIn && tenant == session.tenantCode && protected(path)) {
      await router.push<void>(target.toString());
      return true;
    }
    return false;
  }

  void clearIntake() {
    for (final uploads in storyAttachments.values) {
      uploads.dispose();
    }
    storyAttachments.clear();
    storyTexts.clear();
    unsentText.clear();
    draft = const IntakeDraft();
    resumeReview = false;
    draftMarket = null;
    replyLanguage = null;
    queuedCase = null;
    queuedFiles = const [];
  }

  void checkAccount() {
    approvalAlerts.sync(
      session.signedIn ? '${session.tenantCode}/${session.userId}' : null,
      kr: session.tenantCode == 'KR',
    );
    final current = session.signedIn
        ? '${session.tenantCode}/${session.userId}'
        : null;
    // Signing out, or another account, deletes the last account's drafts.
    unawaited(caseDrafts.sync(current));
    // Signing out, or another account, wipes the last account's chosen lawyers.
    unawaited(chosenLawyers.sync(current));
    if ((previousAccount != null && previousAccount != current) ||
        (session.signedIn &&
            draftMarket != null &&
            draftMarket != session.tenantCode)) {
      clearIntake();
    }
    previousAccount = current;
  }

  void saveDraft(IntakeDraft value) {
    draft = value;
    resumeReview = true;
    router.go(session.signedIn ? '/cases/new' : '/signin?next=/cases/new');
  }

  /// The draft New case continues, from Drafts on Cases.
  SavedCaseDraft? saved(GoRouterState s) =>
      caseDrafts.byId(s.uri.queryParameters['draft']);

  void caseCreated(String caseId, List<XFile> files) {
    chosenLawyers.attach(caseId);
    queuedCase = caseId;
    queuedFiles = List.unmodifiable(files);
    draft = const IntakeDraft();
    resumeReview = false;
    final path = '/cases/${Uri.encodeComponent(caseId)}';
    router.go(queuedFiles.isEmpty ? '$path/conversation' : '$path/documents');
  }

  List<XFile> takeProof(String id) {
    if (queuedCase != id) return const [];
    final files = queuedFiles;
    queuedCase = null;
    queuedFiles = const [];
    return files;
  }

  Future<void> leaveAccount() async {
    final cleanup = session.signOut();
    router.go('/');
    await cleanup;
  }

  bool get native => widget.connectAccount ?? session.supportsNativeAuth;

  /// One case's own address, /cases/:id (not /cases/new or /cases/intake).
  static final caseHome = RegExp(r'^/cases/(?!(?:new|intake)$)[A-Za-z0-9_-]+$');
  bool routerReady = false;

  /// The address on screen now, or null before the router's first page.
  String? get shownLocation {
    if (!routerReady) return null;
    final shown = router.routerDelegate.currentConfiguration;
    return shown.isEmpty ? null : shown.uri.toString();
  }

  static final casePath = RegExp(
    r'^/cases(?:/(?:new|[A-Za-z0-9_-]+)(?:/(?:documents|questions|evidence|story|conversation|map))?)?$',
  );
  bool protected(String path) =>
      casePath.hasMatch(path) ||
      RegExp(r'^/conversations(?:/[A-Za-z0-9_-]+)?$').hasMatch(path) ||
      path == '/settings' ||
      path == '/support' ||
      RegExp(r'^/lawyers(?:/[A-Za-z0-9_-]+)?$').hasMatch(path);
  String allowed(String? raw) {
    final uri = raw == null ? null : Uri.tryParse(raw);
    if (uri == null ||
        uri.hasAuthority ||
        uri.hasScheme ||
        uri.hasFragment ||
        !protected(uri.path)) {
      return '/cases';
    }
    return uri.toString();
  }

  @override
  void initState() {
    super.initState();
    session = widget.session ?? SessionController.production();
    nativePreferences.restore();
    approvalAlerts = ApprovalAlerts(session.request);
    session.addListener(checkAccount);
    checkAccount();
    evidence = EvidenceRepository(session);
    cases = CaseRepository(session.request);
    if (native && !kIsWeb) {
      liveDictation = LiveDictationConnector(
        tenant: () => session.signedIn ? session.tenantCode : null,
        channel: () => SocketDictationChannel(
          session.apiOrigin,
          () => session.socketToken,
          // Any authorized request renews an expired access token.
          refresh: () => session.request('GET', '/users/me'),
        ),
      );
    }
    if (native && !kIsWeb) {
      live = AppSocket(
        account: () =>
            session.signedIn ? '${session.tenantCode}/${session.userId}' : null,
        open: () =>
            SocketLiveConnection(session.apiOrigin, () => session.socketToken),
        refresh: () => session.request('GET', '/users/me'),
      );
      session.addListener(live!.sync);
    }
    tours = TourProgress(
      session.request,
      () => session.signedIn ? '${session.tenantCode}/${session.userId}' : null,
    );
    conversations = ConversationRepository(session.request);
    documents = DocumentsRepository(
      request: session.request,
      currentUserId: () => session.userId,
      apiOrigin: session.apiOrigin,
      clientWebOrigin: () => originalSite(session.tenantCode),
    );
    graphs = GraphRepository(session.request);
    graphTabs = GraphAvailability(graphs);
    if (native) session.restore();
    live?.sync();
    router = GoRouter(
      refreshListenable: session,
      redirect: (_, s) {
        final path = s.uri.path;
        final next = allowed(s.uri.queryParameters['next']);
        if (native &&
            (session.restoring || session.restoreError != null) &&
            (protected(path) ||
                const {'/', '/signin', '/restore'}.contains(path))) {
          return path == '/restore'
              ? null
              : Uri(
                  path: '/restore',
                  queryParameters: {
                    'next': protected(path) ? s.uri.toString() : next,
                  },
                ).toString();
        }
        if (session.signedIn) {
          if (['/', '/restore'].contains(path)) return next;
          // A sign-in just now (password, Google, or the sign-up code): a client with no case
          // goes on to its first, through step 2, instead of an empty list.
          if (path == '/signin' || accounts.contains(path)) {
            return Uri(
              path: onboardingPath,
              queryParameters: {'next': next},
            ).toString();
          }
          if (casePath.hasMatch(path) &&
              s.uri.queryParameters['tab'] == 'docs' &&
              RegExp(r'^/cases/[^/]+$').hasMatch(path)) {
            return '$path/documents';
          }
          // A link to a case (or its old ?tab=chat) opens its conversation. Back from one of
          // the case's screens lands on that same address, already on screen: there it
          // stays the case Overview, so a refresh mustn't send it to the chat.
          final tab = s.uri.queryParameters['tab'];
          if (caseHome.hasMatch(path) &&
              (tab == null || tab == 'chat') &&
              s.uri.toString() != shownLocation) {
            final rest = {...s.uri.queryParameters}..remove('tab');
            return Uri(
              path: '$path/conversation',
              queryParameters: rest.isEmpty ? null : rest,
            ).toString();
          }
          return null;
        }
        if (path == '/restore') {
          return next == '/cases'
              ? '/'
              : Uri(
                  path: '/signin',
                  queryParameters: {'next': next},
                ).toString();
        }
        if (path == onboardingPath) return native ? '/signin' : '/';
        if (protected(path)) {
          return native
              ? Uri(
                  path: '/signin',
                  queryParameters: {'next': s.uri.toString()},
                ).toString()
              : '/';
        }

        return null;
      },
      routes: [
        GoRoute(
          path: '/',
          builder: (c, s) => Landing(
            openClient: openDestination,
            initialDraft: draft,
            resumeDraft: resumeReview && draft.story.isNotEmpty,
            onDraftChanged: (value) => draft = value,
            onSaveDraft: native ? saveDraft : null,
            onNativeSignIn: (market) {
              draftMarket = market.code;
              c.go(
                Uri(
                  path: '/signin',
                  queryParameters: {
                    'market': market.code,
                    if (draft.story.trim().isNotEmpty) 'next': '/cases/new',
                  },
                ).toString(),
              );
            },
            onAccount: native
                ? (signIn) =>
                      c.go(signIn ? '/signin' : '/signin?next=/cases/new')
                : null,
            onNativeStart: native
                ? (market) {
                    draftMarket = market.code;
                    c.go(
                      Uri(
                        path: '/signin',
                        queryParameters: {
                          'market': market.code,
                          'next': '/cases/new',
                        },
                      ).toString(),
                    );
                  }
                : null,
          ),
          routes: [
            GoRoute(
              path: 'signin',
              builder: (_, s) => SessionSignInPage(
                session: session,
                initialTenant: s.uri.queryParameters['market'],
                onAccount: openAccount,
                onTerms: reviewTerms,
              ),
            ),
          ],
        ),
        for (final path in accounts)
          GoRoute(
            path: path,
            builder: (_, s) {
              final tenant = pageMarket(s.uri);
              return AccountFlowPage(
                session: session,
                tenant: tenant,
                path: s.uri,
                onTerms: (_, t) => reviewTerms(t),
                onPrivacy: () => openAccount(tenant, Uri(path: '/privacy')),
                onSignIn: () => router.go(
                  Uri(
                    path: '/signin',
                    queryParameters: {
                      'market': tenant,
                      if (s.uri.queryParameters['next'] != null)
                        'next': allowed(s.uri.queryParameters['next']),
                    },
                  ).toString(),
                ),
              );
            },
          ),
        for (final path in policies)
          GoRoute(
            path: path,
            builder: (context, s) => Localizations.override(
              context: context,
              locale: pageMarket(s.uri) == 'KR'
                  ? nativePreferences.koreanLocale
                  : const Locale('en'),
              child: NativePolicyPage(
                tenant: pageMarket(s.uri),
                path: path,
                session: session,
                agree: s.uri.queryParameters['agree'] == '1',
              ),
            ),
          ),
        GoRoute(
          path: onboardingPath,
          builder: (_, s) => OnboardingPrivacyPage(
            key: ValueKey('${session.tenantCode}/${session.userId}'),
            session: session,
            listCases: cases.list,
            next: allowed(s.uri.queryParameters['next']),
            go: (path) => router.go(path),
            onPrivacy: () =>
                openAccount(session.tenantCode!, Uri(path: '/privacy')),
          ),
        ),
        GoRoute(
          path: '/contact',
          builder: (context, s) => Localizations.override(
            context: context,
            locale: pageMarket(s.uri) == 'KR'
                ? nativePreferences.koreanLocale
                : const Locale('en'),
            child: ContactPage(
              tenant: pageMarket(s.uri),
              session: session,
              onHelpTopics: () => router.push(
                session.signedIn
                    ? '/support?from=/contact'
                    : Uri(
                        path: '/help',
                        queryParameters: {'market': pageMarket(s.uri)},
                      ).toString(),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/help',
          builder: (context, s) => Localizations.override(
            context: context,
            locale: pageMarket(s.uri) == 'KR'
                ? nativePreferences.koreanLocale
                : const Locale('en'),
            child: SupportPage(
              audience: SupportAudience.signedOut,
              tenant: pageMarket(s.uri),
              session: session,
              page: '/help',
            ),
          ),
        ),
        GoRoute(
          path: '/support',
          builder: (_, s) => SupportPage(
            key: ValueKey('support/${session.userId}'),
            audience: SupportAudience.signedIn,
            tenant: session.tenantCode!,
            session: session,
            startFlowId: s.uri.queryParameters['flow'],
            page: s.uri.queryParameters['from'] ?? '/settings',
          ),
        ),
        GoRoute(
          path: '/restore',
          builder: (context, s) => Scaffold(
            body: Center(
              child: session.restoreError == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(AppLocalizations.of(context)!.restoreFailed),
                        TextButton(
                          onPressed: session.restore,
                          child: Text(AppLocalizations.of(context)!.retry),
                        ),
                        TextButton(
                          onPressed: session.signOut,
                          child: Text(AppLocalizations.of(context)!.signOut),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        GoRoute(
          path: '/lawyers',
          builder: (_, s) => LawyersPage(
            repo: cases,
            documents: documents,
            tenant: session.tenantCode!,
            openClient: openDestination,
            caseId: s.uri.queryParameters['caseId'],
          ),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, s) => LawyersPage(
                repo: cases,
                documents: documents,
                tenant: session.tenantCode!,
                openClient: openDestination,
                lawyerId: s.pathParameters['id'],
                caseId: s.uri.queryParameters['caseId'],
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/settings',
          builder: (_, s) => s.uri.queryParameters['section'] != null
              ? NativeSettingsPage(
                  tenant: session.tenantCode!,
                  section: s.uri.queryParameters['section']!,
                  session: session,
                )
              : ClientSettings(
                  tenant: session.tenantCode!,
                  openClient: openDestination,
                  signOut: leaveAccount,
                ),
        ),
        GoRoute(
          path: '/conversations',
          builder: (_, _) => ConversationListPage(
            repo: conversations,
            filipino: replyLanguage == 'tl',
          ),
          routes: [
            GoRoute(
              path: ':conversationId',
              builder: (_, s) => conversationPage(
                conversationId: s.pathParameters['conversationId'],
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/cases',
          builder: (_, s) => MyCases(
            documents: documents,
            key: ValueKey('${session.tenantCode}/${session.userId}'),
            repo: cases,
            tenant: session.tenantCode!,
            openClient: openDestination,
            signOut: leaveAccount,
            drafts: caseDrafts,
          ),
          routes: [
            GoRoute(
              path: 'intake',
              builder: (_, s) => Landing(
                openClient: openDestination,
                initialDraft: draft,
                startIntake: true,
                onDraftChanged: (value) => draft = value,
                onSaveDraft: saveDraft,
              ),
            ),
            GoRoute(
              path: 'new',
              builder: (_, s) =>
                  !const {
                    'form',
                    'story',
                  }.contains(s.uri.queryParameters['mode'])
                  ? conversationPage()
                  : CreateCase(
                      initialDraft: saved(s) == null
                          ? draft
                          : const IntakeDraft(),
                      drafts: caseDrafts,
                      saved: saved(s),
                      onSavedAsDraft: () {
                        draft = const IntakeDraft();
                        resumeReview = false;
                      },
                      onReviewConsent: (context) =>
                          reviewVoiceConsent(context, session),
                      confirmConsent: (ctx) =>
                          confirmStoryConsent(ctx, session),
                      confirmRecording: (ctx) =>
                          confirmStoryConsent(ctx, session, recording: true),
                      onStoryChanged: saved(s) != null
                          ? null
                          : (story) => draft = draft.copyWith(story: story),
                      onStoryCreated: (id, files, story) {
                        chosenLawyers.attach(id);
                        storyTexts[id] = story;
                        if (files.isNotEmpty) {
                          storyAttachments.putIfAbsent(
                            id,
                            () => StoryAttachments(id, documents, files),
                          );
                        }
                        draft = const IntakeDraft();
                        resumeReview = false;
                        router.replace(
                          '/cases/${Uri.encodeComponent(id)}/story',
                        );
                      },
                      onCreated: caseCreated,
                      preferForm: s.uri.queryParameters['mode'] == 'form',
                      repo: cases,
                      tenant: session.tenantCode!,
                      openClient: openDestination,
                    ),
            ),
            GoRoute(
              path: ':id',
              // The case itself is its Overview, so back from any of its tabs (Documents,
              // Graph, Conversation) lands here. The chat is at /cases/:id/conversation.
              builder: (_, s) {
                final id = s.pathParameters['id']!;
                final tab = s.uri.queryParameters['tab'];
                return CaseDetails(
                  session: session,
                  key: ValueKey(id),
                  repo: cases,
                  docs: documents,
                  graphTabs: graphTabs,
                  tenant: session.tenantCode!,
                  openClient: openDestination,
                  id: id,
                  showLawyer: tab == 'lawyer',
                  attachments: storyAttachments[id],
                  tour: tours,
                );
              },
              routes: [
                GoRoute(
                  path: 'conversation',
                  builder: (_, s) =>
                      conversationPage(caseId: s.pathParameters['id']),
                ),
                // The old Case map screen: the graph is the one screen now, as on the web.
                GoRoute(
                  path: 'map',
                  redirect: (_, s) =>
                      '/cases/${Uri.encodeComponent(s.pathParameters['id']!)}/graph',
                ),
                GoRoute(
                  path: 'story',
                  builder: (ctx, s) {
                    final id = s.pathParameters['id']!;
                    return StoryReview(
                      key: ValueKey(id),
                      repo: cases,
                      caseId: id,
                      story: storyTexts[id],
                      korean:
                          session.tenantCode == 'KR' &&
                          Localizations.localeOf(ctx).languageCode == 'ko',
                      onQuestions: () => router.push(
                        '/cases/${Uri.encodeComponent(id)}/conversation',
                      ),
                      onEvidence: () => router.push(
                        '/cases/${Uri.encodeComponent(id)}/evidence',
                      ),
                      onOpen: () => router.go(
                        '/cases/${Uri.encodeComponent(id)}?tab=overview',
                      ),
                      onRequestLawyer: session.tenantCode == 'PH'
                          ? null
                          : () => router.push(
                              '/lawyers?caseId=${Uri.encodeQueryComponent(id)}',
                            ),
                    );
                  },
                ),
                GoRoute(
                  path: 'questions',
                  builder: (_, s) =>
                      conversationPage(caseId: s.pathParameters['id']),
                ),
                GoRoute(
                  path: 'evidence',
                  builder: (_, s) => CaseProof(
                    earlyFiles: storyAttachments[s.pathParameters['id']],
                    confirmRecording: (ctx) =>
                        confirmStoryConsent(ctx, session, recording: true),
                    onProofChanged: cases.refresh,
                    documents: documents,
                    caseId: s.pathParameters['id']!,
                    tenant: session.tenantCode!,
                    request: session.request,
                    openClient: openDestination,
                  ),
                ),
                GoRoute(
                  path: 'graph',
                  builder: (_, s) => CaseGraphPage(
                    key: ValueKey(s.pathParameters['id']),
                    caseId: s.pathParameters['id']!,
                    graphs: graphs,
                    documents: documents,
                    tenant: session.tenantCode!,
                    availability: graphTabs,
                    filipino: replyLanguage == 'tl',
                    loadName: () async {
                      final me = await session.request('GET', '/users/me');
                      final name = me is Map ? me['name'] : null;
                      return name is String ? name : null;
                    },
                    onConfirmDate: () => router.go(
                      '/cases/${Uri.encodeComponent(s.pathParameters['id']!)}?tab=overview',
                    ),
                    conversations: conversations,
                    confirmConsent: (ctx) =>
                        ensureConversationConsent(ctx, session),
                  ),
                ),
                GoRoute(
                  path: 'documents',
                  builder: (_, s) => CaseDocuments(
                    caseId: s.pathParameters['id']!,
                    inCaseWorkspace: true,
                    tenant: session.tenantCode,
                    repository: documents,
                    takeInitialFiles: () => takeProof(s.pathParameters['id']!),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    routerReady = true;
  }

  Widget conversationPage({String? caseId, String? conversationId}) {
    final fresh = caseId == null && conversationId == null;
    return ConversationPage(
      key: ValueKey((
        session.tenantCode,
        session.userId,
        caseId,
        conversationId,
      )),
      repo: conversations,
      cases: cases,
      documents: documents,
      tenant: session.tenantCode!,
      caseId: caseId,
      conversationId: conversationId,
      initialLanguage: session.tenantCode == 'PH' ? replyLanguage : null,
      onLanguageChanged: (value) => replyLanguage = value,
      initialDraft: fresh ? draft : const IntakeDraft(),
      onStarted: fresh
          ? (id) {
              draft = const IntakeDraft();
              resumeReview = false;
              router.replace('/conversations/${Uri.encodeComponent(id)}');
            }
          : null,
      onManual: fresh
          ? (value) {
              draft = value;
              router.push('/cases/new?mode=form');
            }
          : null,
      confirmConsent: (ctx) => ensureConversationConsent(ctx, session),
      confirmRecording: (ctx) =>
          confirmStoryConsent(ctx, session, recording: true),
      reviewConsent: (ctx) => reviewVoiceConsent(ctx, session),
      unsent: unsentText,
    );
  }

  @override
  void dispose() {
    clearIntake();
    session.removeListener(checkAccount);
    approvalAlerts.dispose();
    caseDrafts.dispose();
    chosenLawyers.dispose();
    if (live case final socket?) {
      session.removeListener(socket.sync);
      socket.dispose();
    }
    router.dispose();
    evidence.dispose();
    cases.dispose();
    if (widget.session == null) session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([session, nativePreferences]),
    builder: (_, _) => EvidenceScope(
      repository: evidence,
      child: ApprovalAlertsScope(
        alerts: approvalAlerts,
        child: ChosenLawyerScope(
          lawyers: chosenLawyers,
          child: MaterialApp.router(
            locale: session.signedIn
                ? (session.tenantCode == 'KR'
                      ? nativePreferences.koreanLocale
                      : const Locale('en'))
                : null,
            title: 'iLoveLawyer',
            debugShowCheckedModeBanner: false,
            theme: brandTheme(),
            themeMode: nativePreferences.mode,
            darkTheme: brandTheme(brightness: Brightness.dark),
            routerConfig: router,
            builder: (context, child) {
              final notices = ClientNotices(
                session: session,
                openPath: (path) => router.push(path),
                child: child ?? const SizedBox.shrink(),
              );
              final socket = live;
              return socket == null
                  ? notices
                  : LiveUpdates(socket: socket, child: notices);
            },
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      ),
    ),
  );
}
