// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get signIn => 'Sign in';

  @override
  String get headline => 'Get your case in order.';

  @override
  String get intro =>
      'Tell your story and keep the files that support it together.';

  @override
  String get startCase => 'Start a case';

  @override
  String get exampleCase => 'Example case';

  @override
  String get rental => 'Rental deposit';

  @override
  String get exampleDescription =>
      'A payment receipt and the event it supports.';

  @override
  String get explore => 'Explore sample case';

  @override
  String get preview => 'Preview returning client';

  @override
  String get returning => 'Returning client preview';

  @override
  String get myCases => 'My cases';

  @override
  String get fictional => 'Fictional case for this preview';

  @override
  String get oneDocument => '1 document';

  @override
  String get back => 'Back';

  @override
  String get documents => 'Documents';

  @override
  String get overview => 'Overview';

  @override
  String get timeline => 'Case timeline';

  @override
  String get sampleDate => '12 November 2026';

  @override
  String get sampleEvent => 'Paid the rental deposit.';

  @override
  String get originalFile => 'JPG · Original file';

  @override
  String get exampleOriginal => 'Example original';

  @override
  String get receiptDescription =>
      'Fictional payment receipt for a rental deposit dated 12 November 2026.';

  @override
  String get linkedEvent => 'Linked event';

  @override
  String get linkedSample => '12 November 2026 · Paid the rental deposit.';

  @override
  String get chooseSite => 'Choose your market to continue.';

  @override
  String get continueSite => 'Continue';

  @override
  String get cancel => 'Cancel';

  @override
  String get newCase => 'New case';

  @override
  String get signOut => 'Sign out';

  @override
  String get refreshCases => 'Refresh cases';

  @override
  String get emptyCases => 'Your cases will appear here.';

  @override
  String get loadFailed => 'Could not load this information.';

  @override
  String get retry => 'Try again';

  @override
  String get caseOverview => 'Case overview';

  @override
  String get yourNotes => 'Your notes';

  @override
  String get aiSummary => 'AI-generated summary';

  @override
  String get eventTimeline => 'Timeline';

  @override
  String get emptyTimeline => 'No events recorded yet.';

  @override
  String get openOriginal => 'Open original';

  @override
  String get openFailed =>
      'Unable to open the original. Try again from Documents.';

  @override
  String get caseTitle => 'Case title';

  @override
  String get enterTitle => 'Enter a title.';

  @override
  String get area => 'Type of issue';

  @override
  String get noAreas => 'No case areas are available for this market.';

  @override
  String get chooseArea => 'Choose at least one type of issue.';

  @override
  String get jurisdiction => 'Jurisdiction';

  @override
  String get location => 'Location (optional)';

  @override
  String get notes => 'What happened? (optional)';

  @override
  String get creating => 'Creating…';

  @override
  String get create => 'Create case';

  @override
  String get createFailed =>
      'Could not confirm case creation. Check My cases before trying again.';

  @override
  String get restoreFailed => 'Could not restore your session.';

  @override
  String get docLoad => 'Could not load the case files.';

  @override
  String get docCreateFolder => 'Create folder';

  @override
  String get docFolderName => 'Folder name';

  @override
  String get docCreate => 'Create';

  @override
  String get docCreateFail =>
      'Could not create this folder. Refresh and try again.';

  @override
  String docMove(String name) {
    return 'Move $name';
  }

  @override
  String get docUnfiled => 'Unfiled';

  @override
  String get docMoveFail => 'Could not move this file. Refresh and try again.';

  @override
  String get docOpenFail =>
      'Could not open the original. Tap the file to request a new link.';

  @override
  String get docPickFail =>
      'Could not read the selection. Try choosing the files again.';

  @override
  String get docAmbiguous =>
      'Could not confirm. Refresh to check the case before retrying.';

  @override
  String get docUploadFail => 'Upload failed. Try again.';

  @override
  String get docWaiting => 'Waiting';

  @override
  String docSending(int percent) {
    return 'Sending $percent%';
  }

  @override
  String get docConfirming => 'Adding to case';

  @override
  String get docCancelled => 'Cancelled';

  @override
  String get docRetryUpload => 'Retry upload';

  @override
  String get docDismissUpload => 'Dismiss upload';

  @override
  String get docCancelUpload => 'Cancel upload';

  @override
  String get docRefresh => 'Refresh files';

  @override
  String get docAdd => 'Add files';

  @override
  String get docSearch => 'Search by filename or note';

  @override
  String get docFolder => 'Folder';

  @override
  String get docAllFiles => 'All files';

  @override
  String get docEmpty => 'No files here yet.';

  @override
  String get docNoMatch => 'No matching files.';

  @override
  String get docNoOriginal =>
      'This original is unavailable in the mobile viewer.';

  @override
  String get docSecureUrl => 'A secure upload address was unavailable.';

  @override
  String get docStorageFail => 'Storage did not accept the file.';

  @override
  String get docReady => 'Ready';

  @override
  String get docProcessing => 'Processing';

  @override
  String get docPending => 'Pending';

  @override
  String get docFailed => 'Failed';

  @override
  String get market => 'Market';

  @override
  String get emailField => 'Email';

  @override
  String get passwordField => 'Password';

  @override
  String get selectMarket => 'Select your market.';

  @override
  String get chooseMarket => 'Choose your market first.';

  @override
  String get enterEmail => 'Enter your email address.';

  @override
  String get enterPassword => 'Enter your password.';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get keepSession => 'Keep me signed in on this device';

  @override
  String get signingIn => 'Signing in…';

  @override
  String get signInFailure => 'Unable to sign in. Please try again.';

  @override
  String get websiteFailure => 'Could not open this screen. Try again.';

  @override
  String get webSignup => 'Create an account';

  @override
  String get webRecovery => 'Verify or recover your account';

  @override
  String get webStory => 'Tell your story';

  @override
  String get webLawyer => 'View lawyer requests';

  @override
  String get siteFailed => 'Could not open this screen.';

  @override
  String get webHandoffFail => 'Could not open this screen. Try again.';
}
