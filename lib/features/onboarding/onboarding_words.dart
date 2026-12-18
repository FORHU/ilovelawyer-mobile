import '../landing/client_handoff.dart';

/// The first run's words for the region picked: Korean for KR, English for UK and PH, with a
/// Philippine variant where the UK wording (a letting agent, the DPS) wouldn't fit.
class OnboardingWords {
  const OnboardingWords(this.market);
  final Market market;
  bool get korean => market == Market.kr;
  String t(String en, String ko, [String? ph]) =>
      korean ? ko : (market == Market.ph ? (ph ?? en) : en);
}
