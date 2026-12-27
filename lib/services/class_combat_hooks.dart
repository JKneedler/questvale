import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/services/status_effect_service.dart';

// An enemy's attack has just landed on the player (after Armor/resist,
// block and the shield).
class PlayerHitEvent {
  final Enemy attacker;
  final Character character;
  final String encounterId;
  final int damageTaken;
  // The attack's raw size: before damage reduction, Armor/resist, block and
  // the shield (Rage and retaliation measure this).
  final int rawDamage;
  // How much the player's shield soaked, and whether that used it up.
  final int shieldAbsorbed;
  final bool shieldBroke;
  // Whether the player's block stopped the whole hit.
  final bool blocked;

  const PlayerHitEvent({
    required this.attacker,
    required this.character,
    required this.encounterId,
    this.damageTaken = 0,
    this.rawDamage = 0,
    this.shieldAbsorbed = 0,
    this.shieldBroke = false,
    this.blocked = false,
  });

  // The hit did no harm: Blocked, or the shield took all of it.
  bool get fullyStopped => blocked || (shieldAbsorbed > 0 && damageTaken == 0);
}

// What a class's reaction to being hit did that the caller must apply.
class PlayerHitOutcome {
  // Lifesteal earned by self-firing damage the reaction dealt.
  final int lifestealHeal;
  // Whether it changed enemies (damage, kills), so the caller re-reads them.
  final bool enemiesChanged;

  const PlayerHitOutcome({this.lifestealHeal = 0, this.enemiesChanged = false});

  static const none = PlayerHitOutcome();
}

// Class rules that fire on combat events rather than on a cast: being hit
// (Hoarfrost Aegis, Shatterguard; the Warrior's Rage, Openings and
// retaliation), and an enemy dying from any source (Firestorm; later
// Cataclysm). Each class supplies its own; the engines (castSkill, the
// enemy-attack and status reconciles) call them. Built per character by
// SkillService.combatHooksFor, which knows the owned skills and their
// Masteries. The defaults do nothing.
class ClassCombatHooks {
  const ClassCombatHooks();

  static const none = ClassCombatHooks();

  // [dead] just died — from a cast hit, a DoT tick, reflection or other
  // self-firing damage. Its statuses are still on it.
  Future<void> onEnemyKilled(StatusEffectService statuses, Enemy dead) async {}

  // An enemy's attack landed on the player.
  Future<PlayerHitOutcome> onPlayerHit(
          CombatService combat, PlayerHitEvent event) async =>
      PlayerHitOutcome.none;

  // A hit or DoT tick just left [downed] (already saved at 0 HP) for dead.
  // A class that can survive it (the Warrior's Unyielding) saves the
  // character with its new HP and returns it; null lets it fall.
  Future<Character?> saveFromDeath(
          StatusEffectService statuses, Character downed) async =>
      null;

  // Whether an enemy's attack clears its Opening as it starts (so the
  // attack can leave a fresh one). The Warrior's Master of the Field keeps
  // it, and the hit adds a charge instead.
  bool get clearsOpeningsOnAttack => true;

  // A self-buff on the player ran out (Unbreakable's Payback). [strike]
  // lands self-firing Physical damage on an enemy, ignoring Armor, and
  // returns the damage done. Returns the total, for lifesteal.
  Future<int> onSelfBuffEnded(StatusEffectService statuses,
          {required String ownerId,
          required StatusEffectType buff,
          required String encounterId,
          required Future<int> Function(Enemy enemy, double raw)
              strike}) async =>
      0;

  // An enemy's DoT ticked on the player for [rawTick] (its size before
  // Armor/resist and the shield). The Warrior gains Rage from it.
  Future<void> onPlayerDotTick(
      StatusEffectService statuses, String characterId, int rawTick,
      {String? encounterId}) async {}

  // What an enemy attack of [rawDamage] would give the player's class
  // resource, for the nameplate preview ("+N Rage"). Null when the class
  // has nothing to show. [attackerId] is the enemy making it, when known.
  Future<int?> resourcePreviewForAttack(
          StatusEffectService statuses, String characterId, int rawDamage,
          {String? attackerId}) async =>
      null;

  // A cast hit of [skillData] is about to land on [enemy]: a separate
  // multiplier on the hit (1 = none), outside the +% pool. The Warrior
  // spends an Opening here for the counter bonus. Called once per target,
  // so an area hit spends every Opening it touches.
  Future<double> castHitMultiplier(StatusEffectService statuses, Enemy enemy,
          SkillData skillData) async =>
      1;

  // Extra +% on the player's DoT ticks of [type] landing on an enemy now
  // (Hearthfire: per banked Fire mote). Read at tick time.
  Future<double> enemyDotBonus(
          StatusEffectService statuses, StatusEffectType type) async =>
      0;

  // A damaging cast of [skillData] by [casterId] is starting: extra crit
  // chance for every hit of this cast (Shadowstep's "your next hit"). A
  // class that grants it once uses it up here.
  Future<double> takeCastCritBonus(StatusEffectService statuses,
          String casterId, SkillData skillData) async =>
      0;

  // Extra +% lines on one cast hit of [skillData] against [enemy] (the
  // Rogue's Opportunist), pooled with the rest. Called once per target.
  Future<List<double>> castHitLines(StatusEffectService statuses, Enemy enemy,
          SkillData skillData) async =>
      const [];

  // A cast hit of [skillData] just landed on [enemy] and didn't kill it
  // (the Rogue bursts a Dormant Toxin here).
  Future<void> afterCastHit(CombatService combat, Enemy enemy,
      SkillData skillData, String encounterId) async {}

  // An enemy attack is about to land: the class decides its outcome (the
  // Rogue's Mirror, Turncoat and Smoke and Mirrors). A redirect lands it
  // here (CombatService.applyRedirectedAttack) and returns redirected; a
  // miss returns missed. [enemies] is the fight as it stands.
  Future<EnemyAttackOutcome> decideAttack(CombatService combat,
          {required Enemy attacker,
          required EnemyAttackData attack,
          required List<Enemy> enemies,
          required String encounterId}) async =>
      EnemyAttackOutcome.hit;

  // Replaces a cast hit's multiplier on [enemy] (and can add an execute):
  // Marked for Death makes an ambush on a marked enemy hit as a Death
  // Mark. Null leaves the hit alone. May spend what it reads.
  Future<CastHitOverride?> castHitOverride(StatusEffectService statuses,
          Enemy enemy, SkillData skillData) async =>
      null;

  // Brings time-driven class rules up to now in [encounterId] (Creeping
  // Venom), before a reconcile and before each cast can change them.
  Future<void> catchUp(CombatService combat, String encounterId) async {}

  // Whether a cast of [skillData] at [targets] restarts the Rogue's lurk
  // delay; null leaves it to the skill (Unseen returns false).
  Future<bool?> castRestartsLurk(StatusEffectService statuses,
          SkillData skillData, List<Enemy> targets) async =>
      null;

  // Damage-reduction sources on the player for an incoming enemy attack,
  // beyond the shared ones (Winter's Heart: per banked Ice mote).
  Future<List<double>> playerDamageReductionSources(
          StatusEffectService statuses) async =>
      const [];
}

// A cast hit counted as another skill's: its [multiplier] (replacing the
// cast's) and an [executeBelow] share of max health.
class CastHitOverride {
  final double multiplier;
  final double executeBelow;

  const CastHitOverride({required this.multiplier, this.executeBelow = 0});
}
