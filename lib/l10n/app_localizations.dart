import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ko.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ko'),
  ];

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @headline.
  ///
  /// In en, this message translates to:
  /// **'Get your case in order.'**
  String get headline;

  /// No description provided for @intro.
  ///
  /// In en, this message translates to:
  /// **'Tell your story and keep the files that support it together.'**
  String get intro;

  /// No description provided for @startCase.
  ///
  /// In en, this message translates to:
  /// **'Start a case'**
  String get startCase;

  /// No description provided for @exampleCase.
  ///
  /// In en, this message translates to:
  /// **'Example case'**
  String get exampleCase;

  /// No description provided for @rental.
  ///
  /// In en, this message translates to:
  /// **'Rental deposit'**
  String get rental;

  /// No description provided for @exampleDescription.
  ///
  /// In en, this message translates to:
  /// **'A payment receipt and the event it supports.'**
  String get exampleDescription;

  /// No description provided for @explore.
  ///
  /// In en, this message translates to:
  /// **'Explore sample case'**
  String get explore;

  /// No description provided for @preview.
  ///
  /// In en, this message translates to:
  /// **'Preview returning client'**
  String get preview;

  /// No description provided for @returning.
  ///
  /// In en, this message translates to:
  /// **'Returning client preview'**
  String get returning;

  /// No description provided for @myCases.
  ///
  /// In en, this message translates to:
  /// **'My cases'**
  String get myCases;

  /// No description provided for @fictional.
  ///
  /// In en, this message translates to:
  /// **'Fictional case for this preview'**
  String get fictional;

  /// No description provided for @oneDocument.
  ///
  /// In en, this message translates to:
  /// **'1 document'**
  String get oneDocument;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @documents.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get documents;

  /// No description provided for @overview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get overview;

  /// No description provided for @timeline.
  ///
  /// In en, this message translates to:
  /// **'Case timeline'**
  String get timeline;

  /// No description provided for @sampleDate.
  ///
  /// In en, this message translates to:
  /// **'12 November 2026'**
  String get sampleDate;

  /// No description provided for @sampleEvent.
  ///
  /// In en, this message translates to:
  /// **'Paid the rental deposit.'**
  String get sampleEvent;

  /// No description provided for @originalFile.
  ///
  /// In en, this message translates to:
  /// **'JPG · Original file'**
  String get originalFile;

  /// No description provided for @exampleOriginal.
  ///
  /// In en, this message translates to:
  /// **'Example original'**
  String get exampleOriginal;

  /// No description provided for @receiptDescription.
  ///
  /// In en, this message translates to:
  /// **'Fictional payment receipt for a rental deposit dated 12 November 2026.'**
  String get receiptDescription;

  /// No description provided for @linkedEvent.
  ///
  /// In en, this message translates to:
  /// **'Linked event'**
  String get linkedEvent;

  /// No description provided for @linkedSample.
  ///
  /// In en, this message translates to:
  /// **'12 November 2026 · Paid the rental deposit.'**
  String get linkedSample;

  /// No description provided for @chooseSite.
  ///
  /// In en, this message translates to:
  /// **'Choose your market to continue.'**
  String get chooseSite;

  /// No description provided for @continueSite.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueSite;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @newCase.
  ///
  /// In en, this message translates to:
  /// **'New case'**
  String get newCase;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @refreshCases.
  ///
  /// In en, this message translates to:
  /// **'Refresh cases'**
  String get refreshCases;

  /// No description provided for @emptyCases.
  ///
  /// In en, this message translates to:
  /// **'Your cases will appear here.'**
  String get emptyCases;

  /// No description provided for @loadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load this information.'**
  String get loadFailed;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get retry;

  /// No description provided for @caseOverview.
  ///
  /// In en, this message translates to:
  /// **'Case overview'**
  String get caseOverview;

  /// No description provided for @yourNotes.
  ///
  /// In en, this message translates to:
  /// **'Your notes'**
  String get yourNotes;

  /// No description provided for @aiSummary.
  ///
  /// In en, this message translates to:
  /// **'AI-generated summary'**
  String get aiSummary;

  /// No description provided for @eventTimeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get eventTimeline;

  /// No description provided for @emptyTimeline.
  ///
  /// In en, this message translates to:
  /// **'No events recorded yet.'**
  String get emptyTimeline;

  /// No description provided for @openOriginal.
  ///
  /// In en, this message translates to:
  /// **'Open original'**
  String get openOriginal;

  /// No description provided for @openFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to open the original. Try again from Documents.'**
  String get openFailed;

  /// No description provided for @caseTitle.
  ///
  /// In en, this message translates to:
  /// **'Case title'**
  String get caseTitle;

  /// No description provided for @enterTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter a title.'**
  String get enterTitle;

  /// No description provided for @area.
  ///
  /// In en, this message translates to:
  /// **'Type of issue'**
  String get area;

  /// No description provided for @noAreas.
  ///
  /// In en, this message translates to:
  /// **'No case areas are available for this market.'**
  String get noAreas;

  /// No description provided for @chooseArea.
  ///
  /// In en, this message translates to:
  /// **'Choose at least one type of issue.'**
  String get chooseArea;

  /// No description provided for @jurisdiction.
  ///
  /// In en, this message translates to:
  /// **'Jurisdiction'**
  String get jurisdiction;

  /// No description provided for @location.
  ///
  /// In en, this message translates to:
  /// **'Location (optional)'**
  String get location;

  /// No description provided for @notes.
  ///
  /// In en, this message translates to:
  /// **'What happened? (optional)'**
  String get notes;

  /// No description provided for @creating.
  ///
  /// In en, this message translates to:
  /// **'Creating…'**
  String get creating;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create case'**
  String get create;

  /// No description provided for @createFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm case creation. Check My cases before trying again.'**
  String get createFailed;

  /// No description provided for @restoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restore your session.'**
  String get restoreFailed;

  /// No description provided for @docLoad.
  ///
  /// In en, this message translates to:
  /// **'Could not load the case files.'**
  String get docLoad;

  /// No description provided for @docCreateFolder.
  ///
  /// In en, this message translates to:
  /// **'Create folder'**
  String get docCreateFolder;

  /// No description provided for @docFolderName.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get docFolderName;

  /// No description provided for @docCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get docCreate;

  /// No description provided for @docCreateFail.
  ///
  /// In en, this message translates to:
  /// **'Could not create this folder. Refresh and try again.'**
  String get docCreateFail;

  /// No description provided for @docMove.
  ///
  /// In en, this message translates to:
  /// **'Move {name}'**
  String docMove(String name);

  /// No description provided for @docUnfiled.
  ///
  /// In en, this message translates to:
  /// **'Unfiled'**
  String get docUnfiled;

  /// No description provided for @docMoveFail.
  ///
  /// In en, this message translates to:
  /// **'Could not move this file. Refresh and try again.'**
  String get docMoveFail;

  /// No description provided for @docOpenFail.
  ///
  /// In en, this message translates to:
  /// **'Could not open the original. Tap the file to request a new link.'**
  String get docOpenFail;

  /// No description provided for @docPickFail.
  ///
  /// In en, this message translates to:
  /// **'Could not read the selection. Try choosing the files again.'**
  String get docPickFail;

  /// No description provided for @docAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm. Refresh to check the case before retrying.'**
  String get docAmbiguous;

  /// No description provided for @docUploadFail.
  ///
  /// In en, this message translates to:
  /// **'Upload failed. Try again.'**
  String get docUploadFail;

  /// No description provided for @docWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get docWaiting;

  /// No description provided for @docSending.
  ///
  /// In en, this message translates to:
  /// **'Sending {percent}%'**
  String docSending(int percent);

  /// No description provided for @docConfirming.
  ///
  /// In en, this message translates to:
  /// **'Adding to case'**
  String get docConfirming;

  /// No description provided for @docCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get docCancelled;

  /// No description provided for @docRetryUpload.
  ///
  /// In en, this message translates to:
  /// **'Retry upload'**
  String get docRetryUpload;

  /// No description provided for @docDismissUpload.
  ///
  /// In en, this message translates to:
  /// **'Dismiss upload'**
  String get docDismissUpload;

  /// No description provided for @docCancelUpload.
  ///
  /// In en, this message translates to:
  /// **'Cancel upload'**
  String get docCancelUpload;

  /// No description provided for @docRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh files'**
  String get docRefresh;

  /// No description provided for @docAdd.
  ///
  /// In en, this message translates to:
  /// **'Add files'**
  String get docAdd;

  /// No description provided for @docSearch.
  ///
  /// In en, this message translates to:
  /// **'Search by filename or note'**
  String get docSearch;

  /// No description provided for @docFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get docFolder;

  /// No description provided for @docAllFiles.
  ///
  /// In en, this message translates to:
  /// **'All files'**
  String get docAllFiles;

  /// No description provided for @docEmpty.
  ///
  /// In en, this message translates to:
  /// **'No files here yet.'**
  String get docEmpty;

  /// No description provided for @docNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching files.'**
  String get docNoMatch;

  /// No description provided for @docNoOriginal.
  ///
  /// In en, this message translates to:
  /// **'This original is unavailable in the mobile viewer.'**
  String get docNoOriginal;

  /// No description provided for @docSecureUrl.
  ///
  /// In en, this message translates to:
  /// **'A secure upload address was unavailable.'**
  String get docSecureUrl;

  /// No description provided for @docStorageFail.
  ///
  /// In en, this message translates to:
  /// **'Storage did not accept the file.'**
  String get docStorageFail;

  /// No description provided for @docReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get docReady;

  /// No description provided for @docProcessing.
  ///
  /// In en, this message translates to:
  /// **'Processing'**
  String get docProcessing;

  /// No description provided for @docPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get docPending;

  /// No description provided for @docFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get docFailed;

  /// No description provided for @market.
  ///
  /// In en, this message translates to:
  /// **'Market'**
  String get market;

  /// No description provided for @emailField.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get emailField;

  /// No description provided for @passwordField.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get passwordField;

  /// No description provided for @selectMarket.
  ///
  /// In en, this message translates to:
  /// **'Select your market.'**
  String get selectMarket;

  /// No description provided for @chooseMarket.
  ///
  /// In en, this message translates to:
  /// **'Choose your market first.'**
  String get chooseMarket;

  /// No description provided for @enterEmail.
  ///
  /// In en, this message translates to:
  /// **'Enter your email address.'**
  String get enterEmail;

  /// No description provided for @enterPassword.
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get enterPassword;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @keepSession.
  ///
  /// In en, this message translates to:
  /// **'Keep me signed in on this device'**
  String get keepSession;

  /// No description provided for @signingIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get signingIn;

  /// No description provided for @signInFailure.
  ///
  /// In en, this message translates to:
  /// **'Unable to sign in. Please try again.'**
  String get signInFailure;

  /// No description provided for @websiteFailure.
  ///
  /// In en, this message translates to:
  /// **'Could not open this screen. Try again.'**
  String get websiteFailure;

  /// No description provided for @webSignup.
  ///
  /// In en, this message translates to:
  /// **'Create an account'**
  String get webSignup;

  /// No description provided for @webRecovery.
  ///
  /// In en, this message translates to:
  /// **'Verify or recover your account'**
  String get webRecovery;

  /// No description provided for @webStory.
  ///
  /// In en, this message translates to:
  /// **'Tell your story'**
  String get webStory;

  /// No description provided for @webLawyer.
  ///
  /// In en, this message translates to:
  /// **'View lawyer requests'**
  String get webLawyer;

  /// No description provided for @siteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this screen.'**
  String get siteFailed;

  /// No description provided for @webHandoffFail.
  ///
  /// In en, this message translates to:
  /// **'Could not open this screen. Try again.'**
  String get webHandoffFail;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ko'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ko':
      return AppLocalizationsKo();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
