import '../../story_generation/domain/literary_quality_models.dart';

enum PublishingPlatformTrack {
  qidian(
    shortLabel: '起点',
    displayName: '起点中文网',
    focusSummary: '黄金三章强钩子、升级与悬念节奏、世界观展开、章末断章拉扯',
    promptDirective:
        'Target platform: Qidian (起点中文网). Prioritize strong opening hooks, '
        'clear progression/escalation beats, controlled worldbuilding reveal, '
        'and end-of-chapter cliffhanger tension that drives next-chapter clicks.',
    weights: {
      'scenePressure': 0.24,
      'completenessAndTurn': 0.22,
      'informationControl': 0.18,
      'coherence': 0.14,
      'characterVoice': 0.10,
      'paragraphFunction': 0.06,
      'prosePrecision': 0.06,
    },
  ),
  jjwxc(
    shortLabel: '晋江',
    displayName: '晋江文学城',
    focusSummary: '人物关系张力、人设魅力与苏感、细腻情感拉扯、对白潜台词',
    promptDirective:
        'Target platform: Jinjiang (晋江文学城). Prioritize distinctive character '
        'voice, relationship/emotional tension, nuanced psychological beats, '
        'and memorable dialogue subtext.',
    weights: {
      'characterVoice': 0.28,
      'scenePressure': 0.20,
      'prosePrecision': 0.16,
      'completenessAndTurn': 0.14,
      'coherence': 0.10,
      'paragraphFunction': 0.06,
      'informationControl': 0.06,
    },
  ),
  tomato(
    shortLabel: '番茄',
    displayName: '番茄小说',
    focusSummary: '黄金300字极速入戏、强冲突强爽点密集、短段快节奏、竖屏高留存',
    promptDirective:
        'Target platform: Tomato Novel (番茄小说). Prioritize immediate opening '
        'conflict within the first 300 characters, crisp mobile-friendly '
        'paragraphs, dense payoff/reversal beats, and zero slow preamble.',
    weights: {
      'scenePressure': 0.26,
      'completenessAndTurn': 0.24,
      'paragraphFunction': 0.18,
      'informationControl': 0.12,
      'characterVoice': 0.10,
      'coherence': 0.06,
      'prosePrecision': 0.04,
    },
  ),
  qimao(
    shortLabel: '七猫',
    displayName: '七猫免费小说',
    focusSummary: '直白好读、强代入感、高密度情绪起伏与反转、接地气叙事节奏',
    promptDirective:
        'Target platform: Qimao (七猫免费小说). Prioritize clear, accessible '
        'storytelling, strong reader immersion and protagonist agency, clear '
        'stakes, and satisfying emotional reversals.',
    weights: {
      'scenePressure': 0.22,
      'completenessAndTurn': 0.22,
      'coherence': 0.18,
      'characterVoice': 0.16,
      'paragraphFunction': 0.12,
      'informationControl': 0.06,
      'prosePrecision': 0.04,
    },
  ),
  literary(
    shortLabel: '纯文学',
    displayName: '纯文学',
    focusSummary: '叙事克制与留白、语言质感与意象、人物复杂性、主题纵深',
    promptDirective:
        'Target track: Literary Fiction (纯文学). Prioritize linguistic '
        'precision, narrative restraint and white space, psychological depth, '
        'subtext over exposition, and thematic resonance.',
    weights: {
      'prosePrecision': 0.28,
      'characterVoice': 0.20,
      'paragraphFunction': 0.16,
      'informationControl': 0.14,
      'coherence': 0.10,
      'scenePressure': 0.06,
      'completenessAndTurn': 0.06,
    },
  );

  const PublishingPlatformTrack({
    required this.shortLabel,
    required this.displayName,
    required this.focusSummary,
    required this.promptDirective,
    required this.weights,
  });

  final String shortLabel;
  final String displayName;
  final String focusSummary;
  final String promptDirective;
  final Map<String, double> weights;

  double computePlatformScore(CraftScore craft) {
    var weightedSum = 0.0;
    var weightTotal = 0.0;
    for (final entry in weights.entries) {
      final score = craft.dimensions[entry.key];
      if (score != null) {
        weightedSum += score * entry.value;
        weightTotal += entry.value;
      }
    }
    if (weightTotal <= 0) return craft.craftOverall;
    return weightedSum / weightTotal;
  }

  List<String> buildPlatformSuggestions(CraftScore craft) {
    final dims = craft.dimensions;
    final pressure = dims['scenePressure'] ?? 0.0;
    final turn = dims['completenessAndTurn'] ?? 0.0;
    final voice = dims['characterVoice'] ?? 0.0;
    final prose = dims['prosePrecision'] ?? 0.0;
    final info = dims['informationControl'] ?? 0.0;
    final paragraph = dims['paragraphFunction'] ?? 0.0;
    final coherence = dims['coherence'] ?? 0.0;

    final advice = <String>[];
    switch (this) {
      case PublishingPlatformTrack.qidian:
        if (pressure < 82) {
          advice.add('起点追读看重压迫感与危机递增，建议强化本章冲突升级或主角破局筹码。');
        }
        if (turn < 82) {
          advice.add('章末转折与断章钩子偏弱，建议在结尾留出明确悬念或下一章核心期待。');
        }
        if (info < 82) {
          advice.add('世界观/规则信息释放略显平铺，建议将设定融进冲突博弈而非集中说明。');
        }
        if (advice.isEmpty) {
          advice.add('本章在冲突张力、推进节奏与章末钩子上契合起点连载追读标准。');
        }
      case PublishingPlatformTrack.jjwxc:
        if (voice < 84) {
          advice.add('晋江读者高度敏感人物声线与人设魅力，建议强化角色独特口吻与互动微表情。');
        }
        if (pressure < 80) {
          advice.add('人物关系拉扯与情绪张力还可以更集中，避免剧情信息冲淡情感焦点。');
        }
        if (prose < 80) {
          advice.add('细腻度与画面感可再打磨，把直白情绪词换成动作和眼神细节。');
        }
        if (advice.isEmpty) {
          advice.add('本章人设辨识度与情感拉扯自然到位，符合晋江偏好。');
        }
      case PublishingPlatformTrack.tomato:
        if (pressure < 84) {
          advice.add('番茄读者滑走极快，建议把核心冲突前移到前 300 字内并拉高爽点密度。');
        }
        if (paragraph < 82) {
          advice.add('部分段落偏长或铺垫偏慢，建议拆短句段、每段只承担一个推进动作。');
        }
        if (turn < 82) {
          advice.add('本章反转/回报感不够干脆，建议强化打脸、获益或悬念爆发节点。');
        }
        if (advice.isEmpty) {
          advice.add('本章开篇入戏快、节奏干脆利落，适合番茄竖屏高留存阅读。');
        }
      case PublishingPlatformTrack.qimao:
        if (coherence < 82) {
          advice.add('七猫读者偏好顺滑直白的阅读体验，建议理顺因果衔接、减少晦涩跳切。');
        }
        if (turn < 82) {
          advice.add('情绪起伏与反转幅度可再拉大，让读者清晰感受到主角的处境变化。');
        }
        if (voice < 80) {
          advice.add('主角立场与代入感可更鲜明，对话更接地气、少用书面腔。');
        }
        if (advice.isEmpty) {
          advice.add('本章好读流畅、代入感与反转节奏扎实，契合七猫免费阅读定位。');
        }
      case PublishingPlatformTrack.literary:
        if (prose < 86) {
          advice.add('纯文学看重语言质感与精确度，建议删去陈词滥调与多余形容词，强化意象密度。');
        }
        if (info < 84) {
          advice.add('部分叙事解释偏满，建议保留潜台词与留白，让读者从细节自行体会。');
        }
        if (voice < 84) {
          advice.add('人物内心层次与声音独特性可继续深挖，避免功能化台词。');
        }
        if (advice.isEmpty) {
          advice.add('本章语言克制有质感、人物与意象层次完整，具备良好纯文学完成度。');
        }
    }
    return advice;
  }
}
