import 'package:flutter/widgets.dart';

class IntakeCopy {
  final bool ko;
  IntakeCopy(BuildContext context)
    : ko = Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String kr) => ko ? kr : en;
  String get getting => t('Getting started', '시작하기');
  String get lead => t(
    'Start with what you remember. You can add the files that tell the rest of the story.',
    '기억나는 일부터 이야기해 주세요. 나머지 내용을 뒷받침하는 자료는 함께 추가할 수 있어요.',
  );
  String get tell => t('Tell your story', '내 이야기 적기');
  String get tellNote => t(
    'Use your own words. A few lines are enough.',
    '몇 줄이면 충분해요. 편하게 적어 주세요.',
  );
  String get proof => t('Add proof', '자료 추가하기');
  String get proofNote => t(
    'Bring screenshots, receipts or other files.',
    '스크린샷이나 영수증 등 관련 파일을 준비하세요.',
  );
  String get review => t('Review your case', '내 사건 확인하기');
  String get reviewNote => t(
    'See your account and supporting files together.',
    '작성한 이야기와 첨부 자료를 한눈에 확인하세요.',
  );
  String get story => t('Your story', '내 이야기');
  String get files => t('Files', '첨부 파일');
  String get noFiles => t('No files added', '첨부한 파일이 없습니다.');
  String get stepStory => t('Step 1 of 3 · Your story', '1/3단계 · 내 이야기');
  String get stepProof =>
      t('Step 2 of 3 · Optional proof', '2/3단계 · 자료 첨부(선택)');
  String get stepReview => t('Step 3 of 3 · Review', '3/3단계 · 확인');
}
