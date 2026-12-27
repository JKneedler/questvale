import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 Cryomancer passive (vault: Mage skill tree): enemies you Freeze
// are left Slowed (charged) when they thaw, so the next lock is ready once
// thaw immunity ends. No stat; Ice Spike and Absolute Zero set the
// rimeEternal marker when they Freeze, and StatusEffectService applies the
// Slow when the Freeze ends.
class RimeEternal extends BasePassiveSkill {
  RimeEternal({
    super.id = 'mage-5-rime_eternal',
    required super.data,
    required super.level,
  });

  @override
  String get description => data.description;
}
