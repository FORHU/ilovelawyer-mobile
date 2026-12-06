// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String get signIn => '로그인';

  @override
  String get headline => '내 사건을 한곳에 정리하세요.';

  @override
  String get intro => '어떤 일이 있었는지 기록하고 관련 자료를 함께 보관하세요.';

  @override
  String get startCase => '사건 시작하기';

  @override
  String get exampleCase => '예시 사건';

  @override
  String get rental => '임대차 보증금';

  @override
  String get exampleDescription => '보증금 지급 기록과 그 근거가 되는 영수증을 살펴보세요.';

  @override
  String get explore => '예시 사건 보기';

  @override
  String get preview => '기존 이용자 화면 미리보기';

  @override
  String get returning => '기존 이용자 화면 미리보기';

  @override
  String get myCases => '내 사건';

  @override
  String get fictional => '미리보기용 가상 사건입니다.';

  @override
  String get oneDocument => '자료 1개';

  @override
  String get back => '뒤로';

  @override
  String get documents => '자료';

  @override
  String get overview => '개요';

  @override
  String get timeline => '사건 경과';

  @override
  String get sampleDate => '2026년 11월 12일';

  @override
  String get sampleEvent => '임대차 보증금을 지급했습니다.';

  @override
  String get originalFile => 'JPG · 원본 파일';

  @override
  String get exampleOriginal => '예시 원본';

  @override
  String get receiptDescription => '2026년 11월 12일 임대차 보증금 지급을 보여주는 가상 영수증입니다.';

  @override
  String get linkedEvent => '연결된 사건 기록';

  @override
  String get linkedSample => '2026년 11월 12일 · 임대차 보증금을 지급했습니다.';

  @override
  String get chooseSite => '계속하려면 국가를 선택하세요.';

  @override
  String get continueSite => '계속';

  @override
  String get cancel => '취소';

  @override
  String get newCase => '새 사건';

  @override
  String get signOut => '로그아웃';

  @override
  String get refreshCases => '사건 새로고침';

  @override
  String get emptyCases => '등록한 사건이 여기에 표시됩니다.';

  @override
  String get loadFailed => '정보를 불러오지 못했습니다.';

  @override
  String get retry => '다시 시도';

  @override
  String get caseOverview => '사건 개요';

  @override
  String get yourNotes => '내 메모';

  @override
  String get aiSummary => 'AI 생성 요약';

  @override
  String get eventTimeline => '사건 경과';

  @override
  String get emptyTimeline => '아직 기록된 사건 경과가 없습니다.';

  @override
  String get openOriginal => '원본 열기';

  @override
  String get openFailed => '원본을 열 수 없습니다. 자료 화면에서 다시 시도하세요.';

  @override
  String get caseTitle => '사건 제목';

  @override
  String get enterTitle => '제목을 입력하세요.';

  @override
  String get area => '사건 유형';

  @override
  String get noAreas => '선택한 지역에 등록된 사건 유형이 없습니다.';

  @override
  String get chooseArea => '사건 유형을 하나 이상 선택하세요.';

  @override
  String get jurisdiction => '관할';

  @override
  String get location => '장소(선택)';

  @override
  String get notes => '어떤 일이 있었나요? (선택)';

  @override
  String get creating => '생성 중…';

  @override
  String get create => '사건 만들기';

  @override
  String get createFailed => '사건 생성을 확인할 수 없습니다. 다시 시도하기 전에 내 사건을 확인하세요.';

  @override
  String get restoreFailed => '로그인 상태를 복원하지 못했습니다.';

  @override
  String get docLoad => '사건 자료를 불러올 수 없습니다.';

  @override
  String get docCreateFolder => '폴더 만들기';

  @override
  String get docFolderName => '폴더 이름';

  @override
  String get docCreate => '만들기';

  @override
  String get docCreateFail => '폴더를 만들 수 없습니다. 새로고침한 후 다시 시도하세요.';

  @override
  String docMove(String name) {
    return '$name 이동';
  }

  @override
  String get docUnfiled => '미분류';

  @override
  String get docMoveFail => '파일을 이동할 수 없습니다. 새로고침한 후 다시 시도하세요.';

  @override
  String get docOpenFail => '원본을 열 수 없습니다. 파일을 눌러 새 링크를 요청하세요.';

  @override
  String get docPickFail => '선택한 파일을 읽을 수 없습니다. 파일을 다시 선택하세요.';

  @override
  String get docAmbiguous =>
      '등록 여부를 확인할 수 없습니다. 다시 시도하기 전에 새로고침하여 자료 목록을 확인하세요.';

  @override
  String get docUploadFail => '업로드하지 못했습니다. 다시 시도하세요.';

  @override
  String get docWaiting => '대기 중';

  @override
  String docSending(int percent) {
    return '전송 중 $percent%';
  }

  @override
  String get docConfirming => '사건에 자료를 추가하는 중';

  @override
  String get docCancelled => '취소됨';

  @override
  String get docRetryUpload => '업로드 다시 시도';

  @override
  String get docDismissUpload => '업로드 목록에서 지우기';

  @override
  String get docCancelUpload => '업로드 취소';

  @override
  String get docRefresh => '자료 새로고침';

  @override
  String get docAdd => '파일 추가';

  @override
  String get docSearch => '파일 이름 또는 메모로 검색';

  @override
  String get docFolder => '폴더';

  @override
  String get docAllFiles => '모든 파일';

  @override
  String get docEmpty => '아직 파일이 없습니다.';

  @override
  String get docNoMatch => '검색 결과가 없습니다.';

  @override
  String get docNoOriginal => '이 원본은 모바일에서 열 수 없습니다.';

  @override
  String get docSecureUrl => '안전한 업로드 주소를 가져올 수 없습니다.';

  @override
  String get docStorageFail => '파일을 저장하지 못했습니다.';

  @override
  String get docReady => '준비됨';

  @override
  String get docProcessing => '처리 중';

  @override
  String get docPending => '처리 대기 중';

  @override
  String get docFailed => '처리 실패';

  @override
  String get market => '지역';

  @override
  String get emailField => '이메일';

  @override
  String get passwordField => '비밀번호';

  @override
  String get selectMarket => '이용할 지역을 선택하세요.';

  @override
  String get chooseMarket => '먼저 이용할 지역을 선택하세요.';

  @override
  String get enterEmail => '이메일 주소를 입력하세요.';

  @override
  String get enterPassword => '비밀번호를 입력하세요.';

  @override
  String get showPassword => '비밀번호 표시';

  @override
  String get hidePassword => '비밀번호 숨기기';

  @override
  String get keepSession => '이 기기에서 로그인 상태 유지';

  @override
  String get signingIn => '로그인 중…';

  @override
  String get signInFailure => '로그인하지 못했습니다. 다시 시도하세요.';

  @override
  String get websiteFailure => '화면을 열 수 없습니다. 다시 시도해 주세요.';

  @override
  String get webSignup => '가입하기';

  @override
  String get webRecovery => '계정 확인 또는 복구';

  @override
  String get webStory => '이야기로 시작하기';

  @override
  String get webLawyer => '변호사 요청 보기';

  @override
  String get siteFailed => '화면을 열 수 없습니다.';

  @override
  String get webHandoffFail => '화면을 열 수 없습니다. 다시 시도해 주세요.';
}
