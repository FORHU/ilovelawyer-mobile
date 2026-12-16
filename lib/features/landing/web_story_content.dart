// Localized story, ownership and contact wording from ilovelawyer-client 23e137d.
typedef LandingStory = ({
  List<String> headings,
  List<(String, String)> captions,
  List<(String, String, String, String)> photos,
  String client,
  String lawyer,
  String terminal,
  String eyebrow,
  String trustTitle,
  List<(String, String)> trust,
  String feesTitle,
  String feesLead,
  List<(String, String)> fees,
  String closingImage,
  String closingAlt,
  String closingTitle,
  String closingBody,
  String cta,
  String footerNote,
  String disclaimer,
});
const krStory = (
  headings: <String>[
    "휴대폰으로 시작하고, PC에서 이어가세요.",
    "사건이 정리되어 변호사가 검토할 수 있습니다.",
    "요약을 준비하고, 변호사에게 연락할지 직접 정하세요.",
    "참여 중인 독립 변호사의 정보를 살펴보고, 연락할지 직접 정하세요.",
    "변호사와 한곳에서 대화하세요.",
    "서류를 올리면 시간순 정리와 서류 목록 초안을 만듭니다. 추출된 날짜와 이름은 직접 확인하세요.",
    "정리된 사건은, 직접 고른 변호사가 이어받습니다.",
  ],
  captions: <(String, String)>[
    ("01 / 04 · 의뢰인 요약", "사실관계, 날짜, 수사·소송 단계, 합의 상태가 정리된 채로 전달됩니다."),
    ("02 / 04 · 증거 목록", "내용증명, 임대차계약서, 카카오톡 대화, 계좌이체 내역을 종류별로 분류합니다."),
    (
      "03 / 04 · 타임라인",
      "서류에서 가져온 날짜가 타임라인에 표시될 수 있습니다. 법적 기한을 계산하거나 확정하지는 않습니다.",
    ),
    ("04 / 04 · 사건 현황", "의뢰인이 허락한 변호사가 정리된 사실관계와 서류를 검토할 수 있습니다."),
  ],
  photos: <(String, String, String, String)>[
    (
      "assets/story-kr-people-pair-c0.webp",
      "소파에 앉아 태블릿으로 사건 요약을 읽는 의뢰인",
      "assets/story-kr-people-pair-l0.webp",
      "모니터 네 대가 놓인 책상에서 사건을 생각하는 변호사",
    ),
    (
      "assets/story-kr-people-pair-c1.webp",
      "버스에서 휴대폰으로 변호사의 답변을 확인하는 의뢰인",
      "assets/story-kr-people-pair-l1.webp",
      "모니터 네 대가 놓인 책상에서 미소 짓는 변호사",
    ),
    (
      "assets/story-kr-people-pair-c2.webp",
      "주방 식탁에서 메시지를 입력하는 의뢰인",
      "assets/story-kr-people-pair-l2.webp",
      "모니터 네 대가 놓인 책상에서 답장을 쓰는 변호사",
    ),
    (
      "assets/story-kr-people-pair-c3.webp",
      "주방 식탁에서 서류와 휴대폰을 들고 있는 의뢰인",
      "assets/story-kr-people-pair-l3.webp",
      "모니터 네 대가 놓인 책상에서 의뢰인의 서류를 읽는 변호사",
    ),
  ],
  client: "의뢰인",
  lawyer: "변호사",
  terminal: "assets/story-terminal-reveal-m.webp",
  eyebrow: "신뢰",
  trustTitle: "시작하기 전에 알아 두세요",
  trust: <(String, String)>[
    (
      "대한변협 등록 확인",
      "변호사 프로필을 보여 주기 전에 공식 기록으로 대한변호사협회 등록 여부를 확인합니다. 대한변협 홈페이지에서 직접 조회할 수도 있습니다. 등록 확인은 변호사의 서비스를 추천하거나 보증하는 것이 아닙니다.",
    ),
    (
      "변호사가 볼 수 있는 정보",
      "공유하기 전에 어떤 변호사에게 어떤 정보가 왜 전달되는지 보여 드리고, 의뢰인이 확인한 뒤에만 보냅니다. 서류와 AI와의 대화는 직접 고른 변호사가 의뢰를 수락한 뒤에만 열람할 수 있습니다.",
    ),
    ("ilovelawyer 수익 구조", "ilovelawyer의 수익은 변호사용 업무 소프트웨어 구독료에서 나옵니다."),
    (
      "AI와 개인정보",
      "AI는 사건 요약을 만드는 데 사용됩니다. 개인정보는 개인정보처리방침에 정한 목적과 기간 동안 처리하며, 판매하지 않습니다. 법령상 보존 의무가 있는 경우를 제외하고 열람, 정정, 삭제를 요청할 수 있습니다.",
    ),
  ],
  feesTitle: "수락하기 전에 모든 비용을 확인하세요",
  feesLead: "사건 정리와 변호사 상담 요청은 무료입니다.",
  fees: <(String, String)>[
    ("사건 생성은 무료", "사건에 관해 AI와 대화하는 것도 무료입니다."),
    (
      "변호사 보수",
      "변호사를 직접 고르고, 보수는 그 변호사와 직접 약정하고 결제합니다. ilovelawyer는 변호사 보수에서 어떤 수수료도 받지 않습니다.",
    ),
    ("무료 상담 요청", "무료 메시지를 모두 사용한 뒤에도 원하는 변호사에게 무료로 상담을 요청할 수 있습니다."),
  ],
  closingImage: "assets/story-kr-cta.webp",
  closingAlt: "휴대폰을 보며 안도하는 여성",
  closingTitle: "준비되면, 시작하세요.",
  closingBody: "사건에 따라 다르지만, 시작하는 데 10분 정도 걸릴 수 있습니다. 저장하고 나중에 이어갈 수 있습니다.",
  cta: "사건 시작하기",
  footerNote:
      "ilovelawyer는 FORHU Inc.(미국 델라웨어주 법인, File No. 10371682)가 운영합니다. 대표: Jungkwan Shin · 주소: 30 Wall Street, 8th Floor, New York, NY 10005, USA · 고객 문의: ilovelawyer@forhu.ai. ilovelawyer는 법률사무소가 아니며 법률 자문을 제공하지 않습니다. 플랫폼의 변호사는 대한변호사협회에 등록된 독립 변호사입니다.",
  disclaimer:
      "이 서비스는 생성형 AI를 사용합니다. AI 답변은 참고용 정보이며 오류가 있을 수 있고 법률 자문이 아닙니다. 법원 기일이나 기한은 AI 답변에 의존하지 마세요.",
);
const ukStory = (
  headings: <String>[
    "Start on your phone. Pick up on your desktop.",
    "Your case, briefed. Solicitors, ready.",
    "Choose a registered solicitor and send a request.",
    "Your solicitor reviews your request.",
    "Talk to your solicitor in one place.",
    "Upload a letter. See what it means.",
    "Your organised case, picked up by the solicitor you chose.",
  ],
  captions: <(String, String)>[
    (
      "01 / 04 · Client brief",
      "Your brief arrives with the facts, dates and what you want, already in order.",
    ),
    (
      "02 / 04 · Evidence index",
      "Every letter, email and photo you share is tagged and easy to find.",
    ),
    (
      "03 / 04 · Timeline",
      "Events are laid out in order, so nothing gets missed.",
    ),
    (
      "04 / 04 · Case health",
      "A solicitor you authorise can review your organised facts, documents and AI notes, and make their own assessment.",
    ),
  ],
  photos: <(String, String, String, String)>[
    (
      "assets/story-people-quotes-client.webp",
      "Client on the sofa reading her case brief on a tablet",
      "assets/story-terminal-sol-james.webp",
      "Solicitor at a four-screen desk thinking through a case",
    ),
    (
      "assets/story-people-pick-client.webp",
      "Client on a bus choosing a solicitor on his phone",
      "assets/story-terminal-sol-sarah.webp",
      "Solicitor smiling at her four-screen desk",
    ),
    (
      "assets/story-people-msg-split.webp",
      "Client typing a message at her kitchen table",
      "assets/story-terminal-sol-sarah.webp",
      "Solicitor replying from her four-screen desk",
    ),
    (
      "assets/story-people-docs-client.webp",
      "Client at her kitchen table holding a letter and her phone",
      "assets/story-terminal-sol-letter.webp",
      "Solicitor at her four-screen desk reading the client's letter",
    ),
  ],
  client: "Client",
  lawyer: "Solicitor",
  terminal: "assets/story-terminal-reveal-m.webp",
  eyebrow: "Trust",
  trustTitle: "What to know before you start",
  trust: <(String, String)>[
    (
      "Registered solicitors",
      "Every solicitor on ilovelawyer is regulated by the Solicitors Regulation Authority (SRA), the Law Society of Scotland or the Law Society of Northern Ireland. We check each solicitor's registration on their regulator's public register before they can respond. This isn't a recommendation of their services. You can look any solicitor up on their regulator's register yourself.",
    ),
    (
      "What solicitors can see",
      "Before sending, we show what you will share with the solicitor you choose. They can review your summary and check for a conflict of interest. Once they approve your request, your solicitor can read your case, its documents and your chat with the AI.",
    ),
    (
      "How ilovelawyer is paid",
      "Solicitors pay ilovelawyer to use its software. You don't pay us anything. If you hire a solicitor, you pay the solicitor directly. ilovelawyer takes no part of their fee.",
    ),
    (
      "Your data and AI",
      "We use AI to summarise what you tell us. Your information is used to provide the service and is not sold. We never sell it. You can ask to see, correct or delete it, subject to records we must keep by law. See our Privacy Policy for our AI providers.",
    ),
  ],
  feesTitle: "",
  feesLead: "",
  fees: <(String, String)>[],
  closingImage: "assets/story-portrait-cta.webp",
  closingAlt:
      "A woman smiles as she reads a letter at her kitchen table, moving boxes stacked behind her",
  closingTitle: "Ready when you are.",
  closingBody:
      "About ten minutes to describe your situation. Save and come back any time.",
  cta: "Start your case",
  footerNote:
      "ilovelawyer is operated by FORHU Inc., a Delaware corporation (File No. 10371682). Representative: Jungkwan Shin. 30 Wall Street, 8th Floor, New York, NY 10005, USA. Contact: ilovelawyer@forhu.ai.",
  disclaimer:
      "AI guidance, not legal advice. Advice comes from the solicitor you choose.",
);
const operatorNote =
    "ilovelawyer is operated by FORHU Inc., a Delaware corporation (File No. 10371682). Representative: Jungkwan Shin. 30 Wall Street, 8th Floor, New York, NY 10005, USA. Contact: ilovelawyer@forhu.ai.";
const supportEmail = "ilovelawyer@forhu.ai";
