import 'package:flutter/material.dart';

import 'ledger.dart';

class AiPromptPreset {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final String prompt;

  const AiPromptPreset({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.prompt,
  });
}

const List<AiPromptPreset> builtInAiPrompts = [
  AiPromptPreset(
    id: 'standard',
    title: '标准财务体检',
    subtitle: '均衡分析收支、结余率与分类占比',
    icon: Icons.analytics_outlined,
    prompt: defaultAiAnalysisPrompt,
  ),
  AiPromptPreset(
    id: 'student',
    title: '大学生生活费管家',
    subtitle: '聚焦餐饮外卖与月末日均生活费规划',
    icon: Icons.school_outlined,
    prompt:
        '请以亲切实用的“大学生生活费管家”视角，根据所选期间的账单汇总，分析总收支与结余情况，重点审视餐饮、购物、娱乐等日常弹性开支占比。请结合数据中的具体金额，指出最容易导致月末手头紧张的一项开支，并给出三条接地气、不降低生活幸福感的生活费控制建议；不要编造未提供的数据，也不要提供投资理财建议。',
  ),
  AiPromptPreset(
    id: 'latte',
    title: '隐形开支排雷',
    subtitle: '揪出高频小额消费与可省空间',
    icon: Icons.content_cut_rounded,
    prompt:
        '请作为“理性省钱顾问”，根据账单汇总拆解主要支出分类占比，重点识别可能存在的高频弹性消费（如餐饮饮品、网购、娱乐订阅等）。请引用具体金额，测算若将前两大弹性分类缩减 15%～20% 可多留存多少结余，并给出最多三条无痛替代或节流动作；不推断缺少对比的历史趋势。',
  ),
  AiPromptPreset(
    id: 'brief',
    title: '极简三句话速览',
    subtitle: '拒绝长文，10 秒看懂核心结论',
    icon: Icons.bolt_rounded,
    prompt:
        '请用极简风格分析账单汇总，全文严格只输出三条要点（每条不超过 45 字）：1.【收支定性】用具体金额概括本期总收入、总支出与净结余；2.【头号关注】指出占比最高的支出分类及金额；3.【下期行动】给出唯一一条最容易立即执行的记账或控支动作。不要寒暄，不要给投资建议。',
  ),
  AiPromptPreset(
    id: 'saving',
    title: '攒钱加速教练',
    subtitle: '区分刚需与弹性支出，提升结余率',
    icon: Icons.savings_outlined,
    prompt:
        '请作为“温和但坚定的攒钱教练”，根据所选期间的收支与分类汇总，计算当前结余率（若收入为 0 则重点评估支出结构），将分类大致按“固定刚需（如住房、交通、医疗）”与“弹性可选（如购物、娱乐、餐饮改善）”拆解点评，引用实际金额给出三条帮助下个月提升储蓄结余的具体建议，不涉及任何金融投资产品推荐。',
  ),
  AiPromptPreset(
    id: 'roast',
    title: '理性毒舌锐评',
    subtitle: '幽默犀利吐槽消费痛点，清醒自省',
    icon: Icons.local_fire_department_outlined,
    prompt:
        '请用幽默犀利但善意真诚的“损友账单锐评”口吻，根据账单汇总中的真实金额和分类占比，一针见血地点评本期最扎眼的消费去向与结余表现（适当玩梗但尊重用户、不人身攻击），最后收起玩笑，给出两条真正管用的下月省钱实操建议；不编造明细，不提供投资建议。',
  ),
];

AiPromptPreset? matchBuiltInAiPrompt(String text) {
  final normalized = text.trim();
  for (final preset in builtInAiPrompts) {
    if (preset.prompt.trim() == normalized) return preset;
  }
  return null;
}
