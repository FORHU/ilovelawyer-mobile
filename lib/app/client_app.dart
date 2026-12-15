import '../features/lawyers/evidence.dart';
import '../features/cases/voice_consent.dart';
import '../features/cases/case_followup.dart';
import '../features/lawyers/lawyers.dart';
import 'package:file_selector/file_selector.dart';
import 'client_site.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import '../features/settings/native_settings.dart';
import '../features/session/account_flow_page.dart';
import '../design_system/theme.dart';
import '../features/cases/case_pages.dart';
import '../features/cases/client_shell.dart';
import '../features/cases/case_repository.dart';
import '../features/cases/create_case.dart';
import '../features/cases/conversation_repository.dart';
import '../features/cases/conversation_page.dart';
import '../features/cases/conversation_map.dart';
import '../features/cases/story_review.dart';
import '../features/cases/story_attachments.dart';
import '../features/documents/case_documents.dart';
import '../features/landing/landing.dart';
import '../features/session/session_controller.dart';
import '../features/session/session_sign_in_page.dart';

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
  late final ConversationRepository conversations;
  late final DocumentsRepository documents;

  IntakeDraft draft = const IntakeDraft();
  String? previousAccount, draftMarket;
  String? replyLanguage;
  bool resumeReview = false;
  final storyAttachments = <String, StoryAttachments>{};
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

  Future<bool> openDestination(Uri target) async {
    if (target.hasScheme || target.hasAuthority || target.hasFragment) {
      return false;
    }
    final path = target.path;
    if (path == '/contact') {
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
    draft = const IntakeDraft();
    resumeReview = false;
    draftMarket = null;
    replyLanguage = null;
    queuedCase = null;
    queuedFiles = const [];
  }

  void checkAccount() {
    final current = session.signedIn
        ? '${session.tenantCode}/${session.userId}'
        : null;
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

  void caseCreated(String caseId, List<XFile> files) {
    queuedCase = caseId;
    queuedFiles = List.unmodifiable(files);
    draft = const IntakeDraft();
    resumeReview = false;
    final path = '/cases/${Uri.encodeComponent(caseId)}';
    router.go(queuedFiles.isEmpty ? path : '$path/documents');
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
  static final casePath = RegExp(
    r'^/cases(?:/(?:new|[A-Za-z0-9_-]+)(?:/(?:documents|questions|evidence|story|conversation|map))?)?$',
  );
  bool protected(String path) =>
      casePath.hasMatch(path) ||
      RegExp(r'^/conversations(?:/[A-Za-z0-9_-]+)?$').hasMatch(path) ||
      path == '/settings' ||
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
    session.addListener(checkAccount);
    evidence = EvidenceRepository(session);
    cases = CaseRepository(session.request);
    conversations = ConversationRepository(session.request);
    documents = DocumentsRepository(
      request: session.request,
      currentUserId: () => session.userId,
      apiOrigin: session.apiOrigin,
      clientWebOrigin: () => originalSite(session.tenantCode),
    );
    if (native) session.restore();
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
          if (['/', '/signin', '/restore'].contains(path)) return next;
          if (casePath.hasMatch(path) &&
              s.uri.queryParameters['tab'] == 'docs' &&
              RegExp(r'^/cases/[^/]+$').hasMatch(path)) {
            return '$path/documents';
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
                onTerms: (_, t) => openAccount(t, Uri(path: '/terms')),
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
              ),
            ),
          ),
        GoRoute(
          path: '/contact',
          builder: (context, s) => Scaffold(
            appBar: AppBar(),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const FolderCover('Contact'),
                const SizedBox(height: 16),
                ListTile(
                  title: const SelectableText('ilovelawyer@forhu.ai'),
                  trailing: IconButton(
                    tooltip: 'Copy email address',
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(
                        const ClipboardData(text: 'ilovelawyer@forhu.ai'),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Email address copied')),
                        );
                      }
                    },
                  ),
                ),
              ],
            ),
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
                      initialDraft: draft,
                      onReviewConsent: (context) =>
                          reviewVoiceConsent(context, session),
                      confirmConsent: (ctx) =>
                          confirmStoryConsent(ctx, session),
                      confirmRecording: (ctx) =>
                          confirmStoryConsent(ctx, session, recording: true),
                      onStoryCreated: (id, files) {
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
              builder: (_, s) => CaseDetails(
                session: session,
                key: ValueKey(s.pathParameters['id']),
                onReviewConsent: (context) =>
                    reviewVoiceConsent(context, session),
                repo: cases,
                docs: documents,
                tenant: session.tenantCode!,
                openClient: openDestination,
                id: s.pathParameters['id']!,
                overview: s.uri.queryParameters['tab'] == 'overview',
                showLawyer: s.uri.queryParameters['tab'] == 'lawyer',
                attachments: storyAttachments[s.pathParameters['id']],
              ),
              routes: [
                GoRoute(
                  path: 'conversation',
                  builder: (_, s) =>
                      conversationPage(caseId: s.pathParameters['id']),
                ),
                GoRoute(
                  path: 'map',
                  builder: (_, s) => ConversationMapPage(
                    repo: conversations,
                    filipino: replyLanguage == 'tl',
                    documents: documents,
                    caseId: s.pathParameters['id']!,
                  ),
                ),
                GoRoute(
                  path: 'story',
                  builder: (ctx, s) {
                    final id = s.pathParameters['id']!;
                    return StoryReview(
                      key: ValueKey(id),
                      repo: cases,
                      caseId: id,
                      ukRegion: session.tenantCode == 'UK',
                      korean:
                          session.tenantCode == 'KR' &&
                          Localizations.localeOf(ctx).languageCode == 'ko',
                      onQuestions: () => router.push(
                        '/cases/${Uri.encodeComponent(id)}/questions',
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
                  builder: (_, s) => CaseQuestions(
                    onCaseChanged: () {
                      if (mounted) cases.refresh();
                    },
                    confirmRecording: (ctx) =>
                        confirmStoryConsent(ctx, session, recording: true),
                    onReviewConsent: (context) =>
                        reviewVoiceConsent(context, session),
                    caseId: s.pathParameters['id']!,
                    tenant: session.tenantCode!,
                    request: session.request,
                    openClient: openDestination,
                  ),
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
                  path: 'documents',
                  builder: (_, s) => CaseDocuments(
                    caseId: s.pathParameters['id']!,
                    inCaseWorkspace: true,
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
    );
  }

  @override
  void dispose() {
    clearIntake();
    session.removeListener(checkAccount);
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
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
}
