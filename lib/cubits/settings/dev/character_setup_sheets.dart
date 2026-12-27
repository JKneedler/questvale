import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/settings/dev/dev_widgets.dart';
import 'package:questvale/cubits/settings/settings_cubit.dart';
import 'package:questvale/cubits/settings/settings_state.dart';
import 'package:questvale/services/leveling_service.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';

/// Developer → Set level (vault: Account Page, "Character setup and free
/// casting"): pick 1–120, then Apply. Exp goes to 0, health refills, and
/// the skill points those level-ups would have paid are added.
class SetLevelSheet extends StatefulWidget {
  const SetLevelSheet({super.key});

  @override
  State<SetLevelSheet> createState() => _SetLevelSheetState();
}

class _SetLevelSheetState extends State<SetLevelSheet> {
  static const _quick = [1, 20, 40, 60, 80, 120];
  late int _level = context.read<SettingsCubit>().state.character.level;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final current = context.watch<SettingsCubit>().state.character.level;
    int clamp(int v) => v.clamp(1, LevelingService.maxLevel).toInt();
    Widget jump(String label, int to) => QvButton(
          buttonColor: ButtonColor.surfaceContainer,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          onTap: () => setState(() => _level = clamp(to)),
          child: Text(label,
              style: QvType.body.copyWith(color: colorScheme.onSurface)),
        );
    return DevSheetShell(
      title: 'Set level',
      children: [
        Center(
          child: DevStepper(
            value: _level,
            min: 1,
            max: LevelingService.maxLevel,
            valueWidth: 72,
            label: (v) => 'LVL $v',
            onChanged: (v) => setState(() => _level = v),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            jump('-10', _level - 10),
            jump('+10', _level + 10),
            for (final level in _quick) jump('$level', level),
          ],
        ),
        const SizedBox(height: 12),
        QvButton(
          width: double.infinity,
          height: 56,
          buttonColor: ButtonColor.primary,
          darkened: _level == current,
          onTap: _level == current
              ? null
              : () async {
                  final navigator = Navigator.of(context);
                  final messenger = context;
                  await context.read<SettingsCubit>().setLevel(_level);
                  if (!messenger.mounted) return;
                  showMessageToast(messenger, 'Now level $_level');
                  navigator.pop();
                },
          child: Center(
            child: Text(
                _level == current ? 'Level $current' : 'Set level $_level',
                style: QvType.body.copyWith(color: colorScheme.onPrimary)),
          ),
        ),
      ],
    );
  }
}

/// Developer → Skills: every skill of the class, by tier, with its level
/// (0 = not owned), Mastered and Tokens 0–3. Each change saves at once.
class SkillsSheet extends StatelessWidget {
  const SkillsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, state) {
        final cubit = context.read<SettingsCubit>();
        final skills = cubit.classSkills;
        final starter = state.character.characterClass.starterSkillId;
        final tiers = groupBy(skills, (s) => s.tier);
        return DevSheetShell(
          title: 'Skills',
          children: [
            QvButton(
              width: double.infinity,
              height: 48,
              buttonColor: ButtonColor.primary,
              onTap: () async {
                await cubit.masterAllSkills();
                if (context.mounted) {
                  showMessageToast(context, 'Every skill Lv5 and Mastered');
                }
              },
              child: Center(
                child: Text('Every skill Lv5 and Mastered',
                    style: QvType.body.copyWith(color: colorScheme.onPrimary)),
              ),
            ),
            for (final tier in tiers.keys.toList()..sort()) ...[
              DevLabel('Tier $tier'),
              DevWell(
                children: [
                  for (final skill in tiers[tier]!)
                    Builder(builder: (context) {
                      final owned = state.character.skills
                          .firstWhereOrNull((s) => s.skillId == skill.id);
                      final level = owned?.level ?? 0;
                      final mastery = owned == null
                          ? SkillMastery.none
                          : SkillMastery.of(owned);
                      final mastered = owned != null && mastery.isMastered;
                      final tokens = owned?.masteryTokens ?? 0;
                      void save({int? l, bool? m, int? t}) => cubit.setSkill(
                            skill.id,
                            level: l ?? level,
                            mastered:
                                m ?? (l != null && l < 5 ? false : mastered),
                            tokens: t ?? tokens,
                          );
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    skill.name,
                                    style: QvType.body.copyWith(
                                        color: level == 0
                                            ? muted
                                            : colorScheme.onSurface),
                                  ),
                                ),
                                DevStepper(
                                  value: level,
                                  min: skill.id == starter ? 1 : 0,
                                  max: SkillMastery.requiredLevel,
                                  label: (v) => v == 0 ? '-' : 'Lv$v',
                                  valueWidth: 40,
                                  onChanged: (v) => save(l: v),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => save(m: !mastered),
                                  child: SizedBox(
                                    height: 44,
                                    child: Row(
                                      children: [
                                        QvCheckBox(
                                            width: 22,
                                            height: 22,
                                            isChecked: mastered),
                                        const SizedBox(width: 8),
                                        Text('Mastered',
                                            style: QvType.small
                                                .copyWith(color: muted)),
                                      ],
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text('Tokens',
                                    style: QvType.small.copyWith(color: muted)),
                                DevStepper(
                                  value: tokens,
                                  min: 0,
                                  max: owned == null
                                      ? 0
                                      : SkillMastery.maxTokens,
                                  valueWidth: 24,
                                  onChanged: (v) => save(t: v),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
