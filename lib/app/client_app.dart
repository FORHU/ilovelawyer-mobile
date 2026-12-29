import 'dart:async';
import '../features/lawyers/evidence.dart';
import '../features/cases/voice_consent.dart';
import '../features/cases/case_followup.dart';
import '../features/lawyers/chosen_lawyer.dart';
import '../features/lawyers/lawyers.dart';
import 'package:file_selector/file_selector.dart';
import 'client_site.dart';
import '../core/monitoring/error_reporting.dart';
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
import '../features/cases/unsent_text.dart';
import '../features/cases/story_review.dart';
import '../features/cases/story_attachments.dart';
import '../features/documents/case_documents.dart';
import '../features/graph/case_graph_page.dart';
import '../features/graph/graph_repository.dart';
import '../features/landing/landing.dart';
import '../features/onboarding/get_started_sheet.dart';
import '../features/onboarding/kr_terms_page.dart';
import '../features/onboarding/welcome_page.dart';
import '../features/session/signup_controller.dart';
import '../features/session/session_controller.dart';
import '../features/session/session_sign_in_page.dart';
import '../features/notices/approval_alerts.dart';
import '../features/notices/client_notices.dart';
import '../features/support/support_engine.dart';
import '../features/tour/client_tour.dart';
import '../core/app_socket.dart';
import '../features/voice/live_dictation.dart';
import '../features/support/support_page.dart';
import '../features/home/home_page.dart';
import '../features/notices/answer_alerts.dart';
import '../features/notices/offline_bar.dart';
import '../features/settings/account_page.dart';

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

  /// Case chat answers that arrived while their Interview wasn't open.
  late final AnswerAlerts answerAlerts;

  /// Whether the phone has a network; never offline where the app can't tell (tests, the web).
  late final Stream<bool> online;

  /// The case Home shows, once Home has loaded.
  String? homeCaseId;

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

  /// KR's agreement page at sign-up; true when every required item was agreed.
  Future<bool> agreeKr() async {
    draftMarket = 'KR';
    return await router.push<bool>('/agree?market=KR') == true;
  }

  /// What the welcome's Get started sheet does.
  GetStartedActions welcomeActions(BuildContext c) => GetStartedActions(
    onLogIn: (market) => c.go(
      Uri(path: '/signin', queryParameters: {'market': market.code}).toString(),
    ),
    // Google goes straight to the account chooser on the sign-up screen.
    onGoogle: (market) => openAccount(
      market.code,
      Uri(path: '/signup', queryParameters: {'flow': 'start', 'google': '1'}),
    ),
    readTerms: (market) => reviewTerms(market.code),
    agreeKr: (_) => agreeKr(),
    createAccount:
        (market, {required name, required email, required password}) {
          draftMarket = market.code;
          return createAccount(
            session,
            market.code,
            name: name,
            email: email,
            password: password,
          );
        },
    // The code goes out on arrival; sign-up goes on to the first case.
    onCreated: (market, email) => openAccount(
      market.code,
      Uri(
        path: '/verify-email',
        queryParameters: {'email': email, 'from': 'signup', 'flow': 'start'},
      ),
    ),
    onTerms: (market) => openAccount(market.code, Uri(path: '/terms')),
    onPrivacy: (market) => openAccount(market.code, Uri(path: '/privacy')),
  );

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
    final account = session.signedIn
        ? '${session.tenantCode}/${session.userId}'
        : null;
    if (account != previousAccount) {
      answerAlerts.clear();
      homeCaseId = null;
    }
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
    // Files still to upload open the case on its Documents tab, which takes them.
    router.go(queuedFiles.isEmpty ? path : '$path?tab=docs');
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
    r'^/cases(?:/(?:new|[A-Za-z0-9_-]+)(?:/(?:documents|questions|evidence|story|conversation|map|graph))?)?$',
  );

  /// The removed conversations page's old addresses.
  static final conversationsPath = RegExp(
    r'^/conversations(?:/[A-Za-z0-9_-]+)?$',
  );
  bool protected(String path) =>
      casePath.hasMatch(path) ||
      conversationsPath.hasMatch(path) ||
      path == '/home' ||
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
      return '/home';
    }
    return uri.toString();
  }

  @override
  void initState() {
    super.initState();
    session = widget.session ?? SessionController.production();
    nativePreferences.restore();
    approvalAlerts = ApprovalAlerts(session.request);
    answerAlerts = AnswerAlerts(
      isOpen: answersOpen,
      titleOf: (id) async =>
          (await cases.list()).where((c) => c.id == id).firstOrNull?.title,
    );
    online = native && !kIsWeb ? phoneOnline() : const Stream.empty();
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
      answerAlerts.listen(live!.events);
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
      observers: [sentryNavigatorObserver],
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
          // Documents is a tab of the case page now, as on the web: the old page's address
          // opens it there.
          final documentsPage = RegExp(
            r'^(/cases/[^/]+)/documents$',
          ).firstMatch(path);
          if (documentsPage != null && path != '/cases/new/documents') {
            return '${documentsPage.group(1)}?tab=docs';
          }
          // The case's conversation is its Interview tab now, and the account conversations
          // page is gone: their old addresses open the case, or the case list.
          final conversationPage = RegExp(
            r'^(/cases/[^/]+)/conversation$',
          ).firstMatch(path);
          if (conversationPage != null && path != '/cases/new/conversation') {
            return conversationPage.group(1);
          }
          if (conversationsPath.hasMatch(path)) return '/cases';
          // The graph is its own screen, as on the web: a link to the case's Graph tab opens it.
          if (RegExp(r'^/cases/(?!new$)[^/]+$').hasMatch(path) &&
              s.uri.queryParameters['tab'] == 'graph') {
            return '$path/graph';
          }
          return null;
        }
        if (path == '/restore') {
          return next == '/home'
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
          // The app opens on its first run (region, Intake, Case Map, then an account); the web
          // build keeps the public home page.
          builder: (c, s) => native
              ? ListenableBuilder(
                  listenable: nativePreferences,
                  builder: (_, _) => WelcomePage(
                    initialMarket: Market.values
                        .where(
                          (m) =>
                              m.code ==
                              (draftMarket ?? nativePreferences.market),
                        )
                        .firstOrNull,
                    onMarket: (market) {
                      draftMarket = market.code;
                      nativePreferences.setMarket(market.code);
                    },
                    actions: welcomeActions(c),
                  ),
                )
              : Landing(
                  openClient: openDestination,
                  initialDraft: draft,
                  resumeDraft: resumeReview && draft.story.isNotEmpty,
                  onDraftChanged: (value) => draft = value,
                  onNativeSignIn: (market) {
                    draftMarket = market.code;
                    c.go(
                      Uri(
                        path: '/signin',
                        queryParameters: {
                          'market': market.code,
                          if (draft.story.trim().isNotEmpty)
                            'next': '/cases/new',
                        },
                      ).toString(),
                    );
                  },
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
          path: '/agree',
          builder: (context, s) => Localizations.override(
            context: context,
            locale: nativePreferences.koreanLocale,
            child: KrTermsPage(
              readTerms: () => reviewTerms('KR'),
              readPrivacy: () => openAccount('KR', Uri(path: '/privacy')),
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
          path: '/home',
          builder: (_, s) => HomePage(
            key: ValueKey('home/${session.tenantCode}/${session.userId}'),
            repo: cases,
            tenant: session.tenantCode!,
            openClient: openDestination,
            onHomeCase: (id) => homeCaseId = id,
            graph: (c, switchCase) => CaseGraphPage(
              key: ValueKey('home-graph/${c.id}'),
              onHomeTitle: switchCase,
              caseId: c.id,
              graphs: graphs,
              documents: documents,
              tenant: session.tenantCode!,
              availability: graphTabs,
              filipino: replyLanguage == 'tl',
              homeTitle: c.title,
              homeActions: [
                Builder(
                  builder: (context) => IconButton(
                    key: const Key('home-open-case'),
                    tooltip: label(context, 'Open the case', '사건 열기'),
                    icon: const Icon(Icons.folder_open_outlined),
                    onPressed: () =>
                        router.push('/cases/${Uri.encodeComponent(c.id)}'),
                  ),
                ),
                const ApprovalBell(),
              ],
              loadName: () async {
                final me = await session.request('GET', '/users/me');
                final name = me is Map ? me['name'] : null;
                return name is String ? name : null;
              },
              onConfirmDate: () => router.push(
                '/cases/${Uri.encodeComponent(c.id)}?tab=overview',
              ),
              conversations: conversations,
              confirmConsent: (ctx) => ensureConversationConsent(ctx, session),
            ),
          ),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, s) => s.uri.queryParameters['section'] != null
              ? NativeSettingsPage(
                  tenant: session.tenantCode!,
                  section: s.uri.queryParameters['section']!,
                  session: session,
                )
              : AccountPage(
                  key: ValueKey('account/${session.userId}'),
                  tenant: session.tenantCode!,
                  session: session,
                  openClient: openDestination,
                  signOut: leaveAccount,
                ),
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
            loadName: () async {
              final me = await session.request('GET', '/users/me');
              final name = me is Map ? me['name'] : null;
              return name is String ? name : null;
            },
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
            // New case is the story, as on the web (ilovelawyer-client cases/new); `?mode=form` opens
            // the form.
            GoRoute(
              path: 'new',
              builder: (_, s) => CreateCase(
                initialDraft: saved(s) == null ? draft : const IntakeDraft(),
                drafts: caseDrafts,
                saved: saved(s),
                onSavedAsDraft: () {
                  draft = const IntakeDraft();
                  resumeReview = false;
                },
                onReviewConsent: (context) =>
                    reviewVoiceConsent(context, session),
                confirmConsent: (ctx) => confirmStoryConsent(ctx, session),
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
                  router.replace('/cases/${Uri.encodeComponent(id)}/story');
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
              builder: (_, s) {
                final id = s.pathParameters['id']!;
                // A case opens on its tabbed page, on the Interview unless a link names a tab,
                // as the web's case page does (?tab=chat|overview|docs|lawyer). Graph is its own
                // screen, at /cases/:id/graph.
                const tabs = {'chat', 'overview', 'docs', 'lawyer'};
                final asked = s.uri.queryParameters['tab'];
                final tab = tabs.contains(asked) ? asked! : 'chat';
                return CaseDetails(
                  session: session,
                  key: ValueKey(id),
                  repo: cases,
                  docs: documents,
                  graphTabs: graphTabs,
                  tenant: session.tenantCode!,
                  openClient: openDestination,
                  id: id,
                  tab: tab,
                  attachments: storyAttachments[id],
                  tour: tours,
                  documentsTab: () => CaseDocuments(
                    caseId: id,
                    embedded: true,
                    tenant: session.tenantCode,
                    repository: documents,
                    takeInitialFiles: () => takeProof(id),
                  ),
                  unsent: unsentText,
                );
              },
              routes: [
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
                      // The Questions step, as the web's story goes on to (cases/[id]/questions).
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
                    key: ValueKey(s.pathParameters['id']),
                    caseId: s.pathParameters['id']!,
                    tenant: session.tenantCode!,
                    request: session.request,
                    openClient: openDestination,
                    onCaseChanged: cases.refresh,
                    onReviewConsent: (context) =>
                        reviewVoiceConsent(context, session),
                    confirmRecording: (ctx) =>
                        confirmStoryConsent(ctx, session, recording: true),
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
              ],
            ),
          ],
        ),
      ],
    );
    router.routerDelegate.addListener(routeChanged);
  }

  /// The address on screen now.
  Uri get here => router.routerDelegate.currentConfiguration.uri;

  /// Whether [caseId]'s answers are on screen: its Interview, its graph, or Home showing it.
  bool answersOpen(String caseId) {
    final uri = here;
    final page = '/cases/$caseId';
    if (uri.path == page) {
      return (uri.queryParameters['tab'] ?? 'chat') == 'chat';
    }
    return uri.path == '$page/graph' ||
        (uri.path == '/home' && homeCaseId == caseId);
  }

  /// Opening a case's answers clears its answer-ready card and red dot.
  void routeChanged() {
    final uri = here;
    final id = uri.path == '/home'
        ? homeCaseId
        : RegExp(r'^/cases/([^/]+)(?:/graph)?$').firstMatch(uri.path)?.group(1);
    if (id != null && id != 'new' && answersOpen(id)) answerAlerts.opened(id);
  }

  @override
  void dispose() {
    router.routerDelegate.removeListener(routeChanged);
    answerAlerts.dispose();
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
                child: Stack(
                  children: [
                    child ?? const SizedBox.shrink(),
                    // The answer-ready card, over whatever screen is open.
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        bottom: false,
                        child: AnswerReadyCard(
                          open: (id) =>
                              router.go('/cases/${Uri.encodeComponent(id)}'),
                        ),
                      ),
                    ),
                  ],
                ),
              );
              final socket = live;
              final app = AnswerAlertsScope(
                alerts: answerAlerts,
                child: OfflineBar(online: online, child: notices),
              );
              return socket == null
                  ? app
                  : LiveUpdates(socket: socket, child: app);
            },
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      ),
    ),
  );
}
