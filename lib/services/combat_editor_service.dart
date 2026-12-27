import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/skills/shadowstep.dart';
import 'package:questvale/data/skills/vanish.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite/sqflite.dart';

// What a status's strength number means in the combat editor.
enum DevStrength { none, tick, percent, amount }

// The statuses the developer combat editor can put on a target (vault:
// Account Page, "Combat editor"). Not saved anywhere, so its order is free.
// The Warrior's and Rogue's own states (Rage, Shadow, Open, Rigged) come
// with C7 and C11.
enum DevStatus {
  burn,
  poison,
  slow,
  freeze,
  weaknessFire,
  weaknessPoison,
  weaknessPhysical,
  exposed,
  shield,
  // Warrior self-buffs (C7).
  warCry,
  retaliate,
  // Frenzy (Tier 4 passive): stacks 1–5 at the Lv5 +5% each.
  frenzy,
  // Unbreakable (Tier 5 stance): strength = Shield HP regrown per hour.
  unbreakable,
  // Rogue self-buffs (C11). Shadowstep: both parts unused (next attack on
  // you −50%, next damaging cast +25% crit).
  shadowstep,
  // Vanish: the next attack on you deals 30% less (strength = %).
  vanish,
  // Miasma: each enemy attack Poisons the attacker (stacks per attack).
  miasma,
  // Vanishing Act: none of your hits pause the Shadow refill.
  vanishingAct,
  // Puppet Master: every enemy attack is turned onto another enemy.
  puppetMaster;

  String get label {
    switch (this) {
      case DevStatus.burn:
        return 'Burn';
      case DevStatus.poison:
        return 'Poison';
      case DevStatus.slow:
        return 'Slow';
      case DevStatus.freeze:
        return 'Freeze';
      case DevStatus.weaknessFire:
        return 'Fire Weakness';
      case DevStatus.weaknessPoison:
        return 'Poison Weakness';
      case DevStatus.weaknessPhysical:
        return 'Sunder';
      case DevStatus.exposed:
        return 'Exposed';
      case DevStatus.shield:
        return 'Shield';
      case DevStatus.warCry:
        return 'War Cry';
      case DevStatus.retaliate:
        return 'Retaliate';
      case DevStatus.frenzy:
        return 'Frenzy';
      case DevStatus.unbreakable:
        return 'Unbreakable';
      case DevStatus.shadowstep:
        return 'Shadowstep';
      case DevStatus.vanish:
        return 'Vanish';
      case DevStatus.miasma:
        return 'Miasma';
      case DevStatus.vanishingAct:
        return 'Vanishing Act';
      case DevStatus.puppetMaster:
        return 'Puppet Master';
    }
  }

  StatusEffectType get effectType {
    switch (this) {
      case DevStatus.burn:
        return StatusEffectType.burn;
      case DevStatus.poison:
        return StatusEffectType.poison;
      case DevStatus.slow:
        return StatusEffectType.slow;
      case DevStatus.freeze:
        return StatusEffectType.freeze;
      case DevStatus.weaknessFire:
        return StatusEffectType.weaknessFire;
      case DevStatus.weaknessPoison:
        return StatusEffectType.weaknessPoison;
      case DevStatus.weaknessPhysical:
        return StatusEffectType.weaknessPhysical;
      case DevStatus.exposed:
        return StatusEffectType.exposed;
      case DevStatus.shield:
        return StatusEffectType.shield;
      case DevStatus.warCry:
        return StatusEffectType.warCry;
      case DevStatus.retaliate:
        return StatusEffectType.retaliate;
      case DevStatus.frenzy:
        return StatusEffectType.frenzy;
      case DevStatus.unbreakable:
        return StatusEffectType.unbreakable;
      case DevStatus.shadowstep:
        return StatusEffectType.shadowstep;
      case DevStatus.vanish:
        return StatusEffectType.vanish;
      case DevStatus.miasma:
        return StatusEffectType.miasma;
      case DevStatus.vanishingAct:
        return StatusEffectType.vanishingAct;
      case DevStatus.puppetMaster:
        return StatusEffectType.puppetMaster;
    }
  }

  // Enemies take everything but a shield; the player takes the statuses
  // enemies can put on them (Burn, Poison) and a shield.
  bool get onEnemy => this != DevStatus.shield && !effectType.isSelfBuff;
  bool get onPlayer =>
      this == DevStatus.burn ||
      this == DevStatus.poison ||
      this == DevStatus.shield ||
      effectType.isSelfBuff;

  bool get hasStacks =>
      this == DevStatus.burn ||
      this == DevStatus.poison ||
      this == DevStatus.frenzy ||
      this == DevStatus.miasma;

  // Only the statuses a reaction spends carry a charge.
  bool get chargeable =>
      this == DevStatus.burn ||
      this == DevStatus.slow ||
      this == DevStatus.freeze;

  DevStrength get strength {
    switch (this) {
      case DevStatus.burn:
      case DevStatus.poison:
        return DevStrength.tick;
      case DevStatus.weaknessFire:
      case DevStatus.weaknessPoison:
      case DevStatus.weaknessPhysical:
      case DevStatus.warCry:
      case DevStatus.retaliate:
      case DevStatus.vanish:
        return DevStrength.percent;
      case DevStatus.shield:
      case DevStatus.unbreakable:
        return DevStrength.amount;
      default:
        return DevStrength.none;
    }
  }

  Duration get defaultDuration {
    switch (this) {
      case DevStatus.burn:
      case DevStatus.poison:
        return const Duration(hours: 6);
      case DevStatus.freeze:
        return const Duration(hours: 2);
      case DevStatus.weaknessFire:
      case DevStatus.weaknessPoison:
      case DevStatus.weaknessPhysical:
        return const Duration(hours: 8);
      case DevStatus.warCry:
      case DevStatus.retaliate:
      case DevStatus.unbreakable:
      case DevStatus.shadowstep:
      case DevStatus.vanish:
      case DevStatus.miasma:
      case DevStatus.puppetMaster:
        return const Duration(hours: 12);
      case DevStatus.frenzy:
        return const Duration(hours: 6);
      case DevStatus.vanishingAct:
        return const Duration(hours: 2);
      default:
        return const Duration(hours: 4);
    }
  }

  static List<DevStatus> forTarget({required bool player}) => values
      .where((status) => player ? status.onPlayer : status.onEnemy)
      .toList();
}

class DevStatusRequest {
  final DevStatus status;
  final int stacks;
  final Duration duration;
  // A tick's damage, a Weakness % (20 = 20%) or a shield's size; ignored
  // when the status has no strength.
  final int strength;
  final bool charged;

  const DevStatusRequest({
    required this.status,
    this.stacks = 1,
    required this.duration,
    this.strength = 0,
    this.charged = true,
  });
}

// The developer combat editor's writes (vault: Account Page, "Combat
// editor"). Each one only ever touches a test character's fight: a real
// character gets false (or a reason) and nothing changes.
class CombatEditorService {
  final DevRepository devRepository;
  final CharacterRepository characterRepository;
  final EnemyRepository enemyRepository;
  final StatusEffectService statusEffectService;
  final EnemyAttackSchedulingService enemyAttackSchedulingService;
  final ScheduledTimerRepository scheduledTimerRepository;

  CombatEditorService({required Database db})
      : devRepository = DevRepository(db: db),
        characterRepository = CharacterRepository(db: db),
        enemyRepository = EnemyRepository(db: db),
        statusEffectService = StatusEffectService(db: db),
        enemyAttackSchedulingService = EnemyAttackSchedulingService(db: db),
        scheduledTimerRepository = ScheduledTimerRepository(db: db);

  static const notTest = 'Only a test character can be edited.';

  Future<bool> _isTest(String characterId) async =>
      (await devRepository.getFlags(characterId)).isTest;

  // Sets an enemy's health, 0 (dead) to its max.
  Future<bool> setEnemyHealth(String characterId, Enemy enemy, int health,
      {required int maxHealth}) async {
    if (!await _isTest(characterId)) return false;
    await enemyRepository
        .updateEnemy(enemy.copyWith(currentHealth: health.clamp(0, maxHealth)));
    return true;
  }

  // Sets the player's health, 1 to max: dying is left to the enemies.
  Future<bool> setPlayerHealth(String characterId, int health,
      {required int maxHealth}) async {
    if (!await _isTest(characterId)) return false;
    final character = await characterRepository.getCharacterById(characterId);
    await characterRepository.updateCharacter(
        character.copyWith(currentHealth: health.clamp(1, maxHealth)));
    return true;
  }

  // The bank after asking for [fire] and [ice]: each at least 0, and
  // together no more than [cap] (Fire gives way first). Pure.
  static MageMotes motesWithin(MageMotes motes,
      {required int fire, required int ice, required int cap}) {
    final newIce = ice.clamp(0, cap);
    final newFire = fire.clamp(0, cap - newIce);
    return motes.copyWith(fireMotes: newFire, iceMotes: newIce);
  }

  Future<MageMotes?> setMotes(String characterId,
      {required int fire, required int ice, required int cap}) async {
    if (!await _isTest(characterId)) return null;
    final updated = motesWithin(
        await characterRepository.getMageMotes(characterId),
        fire: fire,
        ice: ice,
        cap: cap);
    await characterRepository.updateMageMotes(updated);
    return updated;
  }

  // Sets the Warrior's Rage bar (0–100). Null when this isn't a test
  // character.
  Future<WarriorRage?> setRage(String characterId, int rage) async {
    if (!await _isTest(characterId)) return null;
    return RageService(characterRepository: characterRepository)
        .set(characterId, rage);
  }

  // Sets the Rogue's Shadow bar (0–100) and ends any lurk delay, so it
  // refills from there. Null when this isn't a test character.
  Future<RogueShadow?> setShadow(String characterId, int shadow) async {
    if (!await _isTest(characterId)) return null;
    return ShadowService(characterRepository: characterRepository)
        .set(characterId, shadow);
  }

  // Puts a status on [targetId] (an enemy id, or the character's own id).
  // Returns why it didn't land, or null when it did. A spent status lands
  // with no charge left, ready to test a reaction not firing twice.
  Future<String?> applyStatus(String characterId,
      {required String targetId,
      required String encounterId,
      required DevStatusRequest request}) async {
    if (!await _isTest(characterId)) return notTest;
    final targetIsPlayer = targetId == characterId;
    final status = request.status;
    if (targetIsPlayer ? !status.onPlayer : !status.onEnemy) {
      return '${status.label} can\'t go on ${targetIsPlayer ? 'you' : 'an enemy'}.';
    }
    final duration = request.duration;
    final charges = request.charged ? 1 : 0;
    switch (status) {
      case DevStatus.burn:
      case DevStatus.poison:
        final landed = await statusEffectService.applyDot(
          effectType: status.effectType,
          targetId: targetId,
          encounterId: encounterId,
          tickDamage: request.strength < 1 ? 1 : request.strength,
          applicationDuration: duration,
          stacks: request.stacks < 1 ? 1 : request.stacks,
          stackCap: 15,
          targetIsPlayer: targetIsPlayer,
          charges: charges,
        );
        if (!landed) return 'Immune to ${status.label}.';
        break;
      case DevStatus.slow:
        await statusEffectService.applySlow(
          targetId: targetId,
          encounterId: encounterId,
          affectedTimerKind: ScheduledTimerKind.enemyMove,
          duration: duration,
          charges: charges,
        );
        break;
      case DevStatus.freeze:
        // Thawed would block it; the editor sets up any state on demand.
        await statusEffectService.clearMarker(
            targetId, CombatMarkerType.thawed);
        final landed = await statusEffectService.applyFreeze(
          targetId: targetId,
          encounterId: encounterId,
          duration: duration,
          charges: charges,
        );
        if (!landed) return 'Already Frozen for the 12-hour limit.';
        break;
      case DevStatus.weaknessFire:
      case DevStatus.weaknessPoison:
      case DevStatus.weaknessPhysical:
        final landed = await statusEffectService.applyWeakness(
          targetId: targetId,
          encounterId: encounterId,
          damageType: status.effectType.weaknessDamageType!,
          amount: request.strength / 100,
          duration: duration,
        );
        if (!landed) return 'A stronger ${status.label} is already on.';
        break;
      case DevStatus.exposed:
        await statusEffectService.applyExposed(
            targetId: targetId, encounterId: encounterId, duration: duration);
        break;
      case DevStatus.warCry:
      case DevStatus.retaliate:
        await statusEffectService.applySelfBuff(
          targetId: targetId,
          encounterId: encounterId,
          buff: status.effectType,
          duration: duration,
          magnitude: request.strength / 100,
        );
        break;
      case DevStatus.unbreakable:
        await statusEffectService.applySelfBuff(
          targetId: targetId,
          encounterId: encounterId,
          buff: StatusEffectType.unbreakable,
          duration: duration,
          stacks: 0,
          magnitude: request.strength.toDouble(),
        );
        break;
      case DevStatus.frenzy:
        final stacks = request.stacks.clamp(1, 5).toInt();
        await statusEffectService.applySelfBuff(
          targetId: targetId,
          encounterId: encounterId,
          buff: StatusEffectType.frenzy,
          duration: duration,
          stacks: stacks,
          magnitude: 0.05 * stacks,
        );
        break;
      case DevStatus.shadowstep:
        await statusEffectService.applySelfBuff(
          targetId: targetId,
          encounterId: encounterId,
          buff: StatusEffectType.shadowstep,
          duration: duration,
          stacks: Shadowstep.defenceUnused,
          magnitude: Shadowstep.critBonus,
        );
        break;
      case DevStatus.vanish:
        await statusEffectService.applySelfBuff(
          targetId: targetId,
          encounterId: encounterId,
          buff: StatusEffectType.vanish,
          duration: duration,
          stacks: Vanish.softens,
          magnitude: (request.strength <= 0 ? 30 : request.strength) / 100,
        );
        break;
      case DevStatus.miasma:
        await statusEffectService.applySelfBuff(
          targetId: targetId,
          encounterId: encounterId,
          buff: StatusEffectType.miasma,
          duration: duration,
          magnitude: request.stacks.clamp(1, 3).toDouble(),
        );
        break;
      case DevStatus.vanishingAct:
      case DevStatus.puppetMaster:
        await statusEffectService.applySelfBuff(
          targetId: targetId,
          encounterId: encounterId,
          buff: request.status.effectType,
          duration: duration,
        );
        break;
      case DevStatus.shield:
        final amount = request.strength < 1 ? 1 : request.strength;
        await statusEffectService.applyShield(
          targetId: targetId,
          encounterId: encounterId,
          magnitude: amount,
          duration: duration,
          maxMagnitude: amount,
        );
        break;
    }
    if (status.chargeable && !request.charged) {
      final instance = await statusEffectService.statusEffectRepository
          .getInstance(targetId, status.effectType);
      if (instance != null && instance.charges != 0) {
        await statusEffectService.statusEffectRepository
            .upsertInstance(instance.copyWith(charges: 0));
      }
    }
    return null;
  }

  Future<bool> clearStatus(String characterId,
      {required String targetId, required StatusEffectType effectType}) async {
    if (!await _isTest(characterId)) return false;
    await statusEffectService.removeEffect(targetId, effectType);
    return true;
  }

  // Every status on [targetId], self-buffs and fields included.
  Future<bool> clearAll(String characterId, String targetId) async {
    if (!await _isTest(characterId)) return false;
    final instances = await statusEffectService.statusEffectRepository
        .getInstancesForOwner(targetId);
    for (final instance in instances) {
      await statusEffectService.removeEffect(targetId, instance.effectType);
    }
    return true;
  }

  // Every skill ready again (this character's cooldowns only).
  Future<bool> resetCooldowns(String characterId) async {
    if (!await _isTest(characterId)) return false;
    await scheduledTimerRepository
        .deleteSkillCooldownsForCharacter(characterId);
    return true;
  }

  // Puts a marker on [enemyId] (Open charged, Staggered, Rigged with a
  // trick's code in [stacks]) or takes it off (Open spent), with no side
  // effects.
  Future<bool> setMarker(String characterId,
      {required String enemyId,
      required CombatMarkerType markerType,
      required bool on,
      int stacks = 1}) async {
    if (!await _isTest(characterId)) return false;
    if (on) {
      await statusEffectService.setMarker(enemyId, markerType,
          stacks: stacks,
          // Dormant Toxin ripens from when it was planted; a Death Mark
          // lasts stacks hours from now.
          setAt: markerType == CombatMarkerType.dormantToxin ||
                  markerType == CombatMarkerType.deathMark
              ? Clock.now()
              : null);
    } else {
      await statusEffectService.clearMarker(enemyId, markerType);
    }
    return true;
  }

  // Makes the enemy's attack due now; the next reconcile resolves it. False
  // for a Frozen enemy or one that never attacks.
  Future<bool> attackNow(String characterId, String enemyId) async {
    if (!await _isTest(characterId)) return false;
    return enemyAttackSchedulingService.forceAttackNow(enemyId);
  }
}
