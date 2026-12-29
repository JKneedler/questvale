import 'package:questvale/data/models/quest_potion.dart';
import 'package:questvale/combat_events/away_recap.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/services/reaction_service.dart';
import 'package:equatable/equatable.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/skills/base_active_skill.dart';

enum CombatStatus {
  idle,
  targetingSkill,
  playingSkillAnimation,
  confirmingFlee,
  complete,
  // The player's health hit 0: the quest ends (QuestEncounterCubit
  // .onPlayerDefeated) with the loot earned so far kept.
  defeated,
}

enum SkillTarget {
  none,
  self,
  enemy1,
  enemy2,
  enemy3,
  all;

  int getEnemyIndex() {
    return [
      enemy1,
      enemy2,
      enemy3,
    ].indexOf(this);
  }

  static SkillTarget getEnemyTarget(int enemyIndex) {
    return [
      enemy1,
      enemy2,
      enemy3,
    ][enemyIndex];
  }
}

class CombatState extends Equatable {
  final List<Enemy> enemies;
  final CombatStatus status;
  final SkillTarget target;
  final BaseActiveSkill? targetingSkill;

  // Real enemy-attack timers for this encounter, keyed by Enemy.id —
  // reloaded alongside enemies in CombatCubit.reload().
  final Map<String, ScheduledTimer> attackTimers;

  // Each enemy's next attack after damage reduction (step 0), keyed by
  // Enemy.id: the number its nameplate shows (B10).
  final Map<String, int> nextAttackDamage;

  // What each enemy's next attack would give the player's class resource
  // (the Warrior's "+N Rage"), keyed by Enemy.id. Empty for other classes.
  final Map<String, int> nextAttackResource;

  // The player's own shield and self-buffs (War Cry, Braced, …), shown as
  // badges under the player, with when each one ends.
  final List<StatusEffectInstance> playerStatuses;
  final Map<StatusEffectType, DateTime> playerStatusEnds;

  // Real skill-cooldown timers for this encounter, keyed by skill id
  // (BaseActiveSkill.id / SkillData.id, which are the same string — see
  // CombatService.buildCooldownTimer's payload) — reloaded alongside
  // attackTimers in CombatCubit.reload().
  final Map<String, ScheduledTimer> skillCooldowns;

  // Total HP just lost to enemy attacks resolved by the most recent
  // reload() call — null when that call resolved no attacks. A
  // BlocListener uses this to fire a one-shot damage-taken toast.
  final int? lastEnemyDamageTaken;

  // Each enemy's statuses, keyed by Enemy.id — the nameplate shows them,
  // charged ones bright (reactions can use them) and spent ones dimmed.
  final Map<String, List<StatusEffectInstance>> enemyStatuses;

  // Each enemy's markers (Open, Staggered, …), keyed by Enemy.id. The
  // nameplate shows Open and Staggered; the enemy sheet lists all.
  final Map<String, List<CombatMarker>> enemyMarkers;

  // The player's own markers shown under them: a trick the Rogue rigged on
  // themselves (Master of Tricks) and a live Plague.
  final List<CombatMarker> playerMarkers;

  // The player's running misc potion buffs (C3).
  final List<QuestPotion> playerPotions;

  // The zone's clock markers on the player (Rockfall, the Tide, the
  // Snowstorm, the Abyssal pull): never shown as swatches, read by the
  // modifier chip for its countdown.
  final List<CombatMarker> zoneClocks;

  // Whether a single-target trick can be aimed at the player (Master of
  // Tricks): tapping yourself while aiming one.
  final bool canRigSelf;

  // Thermal Shock: the serial of the last reaction on each enemy, keyed by
  // Enemy.id. A new serial replays the "Shock!" pop over that enemy.
  final Map<String, int> shockSerials;

  // The reactions the most recent cast set off (one-shot, like
  // lastEnemyDamageTaken): a listener turns them into the mote line.
  final List<ReactionEvent> lastReactions;

  // Combat events the most recent reload saved that happened just now
  // (one-shot, like lastReactions): the battlefield plays them as
  // floating numbers.
  final List<CombatEvent> liveEvents;

  // When the next status tick or expiry in this fight is due, so the
  // battlefield reloads on time and a tick plays live.
  final DateTime? nextStatusDue;

  // What happened while the fight wasn't on screen (one-shot): the
  // battlefield opens the "While you were away" sheet for it.
  final AwayRecap? awayRecap;

  // The last recap shown, for the "While away" chip until the fight ends.
  final AwayRecap? lastRecap;

  const CombatState({
    required this.enemies,
    this.status = CombatStatus.idle,
    this.target = SkillTarget.none,
    this.targetingSkill,
    this.attackTimers = const {},
    this.nextAttackDamage = const {},
    this.nextAttackResource = const {},
    this.playerStatuses = const [],
    this.playerStatusEnds = const {},
    this.skillCooldowns = const {},
    this.lastEnemyDamageTaken,
    this.enemyStatuses = const {},
    this.enemyMarkers = const {},
    this.playerMarkers = const [],
    this.playerPotions = const [],
    this.zoneClocks = const [],
    this.canRigSelf = false,
    this.shockSerials = const {},
    this.lastReactions = const [],
    this.liveEvents = const [],
    this.nextStatusDue,
    this.awayRecap,
    this.lastRecap,
  });

  ScheduledTimer? attackTimerFor(Enemy enemy) => attackTimers[enemy.id];

  // Whether the skill being aimed can go on the player (a single-target
  // trick, with Master of Tricks).
  bool get canAimAtSelf {
    final data = targetingSkill?.data;
    return canRigSelf &&
        status == CombatStatus.targetingSkill &&
        data != null &&
        data.category == SkillCategory.trick &&
        data.targetingType == SkillTargetingType.singleEnemy;
  }

  // Whether a skill's hard gate is met before a target is picked: an Open
  // target needs some living enemy to be Open (castSkill checks the chosen
  // one); a Shield needs one up; low health needs < 50% HP; the Rogue's
  // target gates need some living enemy to qualify.
  bool gateMet(SkillGate gate,
      {required int currentHealth, required int maxHealth}) {
    final open = enemies
        .where((e) =>
            e.currentHealth > 0 &&
            (enemyMarkers[e.id] ?? const [])
                .any((m) => m.markerType == CombatMarkerType.open))
        .length;
    final living = enemies.where((e) => e.currentHealth > 0);
    bool anyStatus(bool Function(StatusEffectInstance s) test) =>
        living.any((e) => (enemyStatuses[e.id] ?? const []).any(test));
    final poisonMost = living
        .map((e) => (enemyStatuses[e.id] ?? const [])
            .where((s) => s.effectType == StatusEffectType.poison)
            .fold<int>(0, (most, s) => s.stacks > most ? s.stacks : most))
        .fold<int>(0, (most, n) => n > most ? n : most);
    return gate.met(
        targetOpen: open > 0,
        openEnemies: open,
        hasShield: playerStatuses.any(
            (s) => s.effectType == StatusEffectType.shield && s.magnitude > 0),
        currentHealth: currentHealth,
        maxHealth: maxHealth,
        // The Rogue's: some living enemy qualifies (castSkill checks the
        // chosen one).
        targetExposed:
            anyStatus((s) => s.effectType == StatusEffectType.exposed),
        targetPoisonStacks: poisonMost,
        targetRigged: living.any((e) => (enemyMarkers[e.id] ?? const [])
            .any((m) => m.markerType == CombatMarkerType.rigged)));
  }

  ScheduledTimer? skillCooldownFor(BaseActiveSkill skill) =>
      skillCooldowns[skill.id];

  // lastEnemyDamageTaken deliberately isn't merged with `?? this.field` like
  // the rest of these — it's a one-shot event, not persistent state, so
  // every copyWith call resets it to whatever's passed (null if omitted)
  // rather than carrying an old damage amount forward indefinitely. Only
  // reload() ever passes a real value for it.
  CombatState copyWith({
    List<Enemy>? enemies,
    CombatStatus? status,
    SkillTarget? target,
    BaseActiveSkill? targetingSkill,
    Map<String, ScheduledTimer>? attackTimers,
    Map<String, int>? nextAttackDamage,
    Map<String, int>? nextAttackResource,
    List<StatusEffectInstance>? playerStatuses,
    Map<StatusEffectType, DateTime>? playerStatusEnds,
    Map<String, ScheduledTimer>? skillCooldowns,
    int? lastEnemyDamageTaken,
    Map<String, List<StatusEffectInstance>>? enemyStatuses,
    Map<String, List<CombatMarker>>? enemyMarkers,
    List<CombatMarker>? playerMarkers,
    List<QuestPotion>? playerPotions,
    List<CombatMarker>? zoneClocks,
    bool? canRigSelf,
    Map<String, int>? shockSerials,
    List<ReactionEvent>? lastReactions,
    List<CombatEvent>? liveEvents,
    DateTime? nextStatusDue,
    AwayRecap? awayRecap,
    AwayRecap? lastRecap,
  }) {
    return CombatState(
        enemies: enemies ?? this.enemies,
        status: status ?? this.status,
        target: target ?? this.target,
        targetingSkill: targetingSkill ?? this.targetingSkill,
        attackTimers: attackTimers ?? this.attackTimers,
        nextAttackDamage: nextAttackDamage ?? this.nextAttackDamage,
        nextAttackResource: nextAttackResource ?? this.nextAttackResource,
        playerStatuses: playerStatuses ?? this.playerStatuses,
        playerStatusEnds: playerStatusEnds ?? this.playerStatusEnds,
        skillCooldowns: skillCooldowns ?? this.skillCooldowns,
        lastEnemyDamageTaken: lastEnemyDamageTaken,
        enemyStatuses: enemyStatuses ?? this.enemyStatuses,
        enemyMarkers: enemyMarkers ?? this.enemyMarkers,
        playerMarkers: playerMarkers ?? this.playerMarkers,
        playerPotions: playerPotions ?? this.playerPotions,
        zoneClocks: zoneClocks ?? this.zoneClocks,
        canRigSelf: canRigSelf ?? this.canRigSelf,
        shockSerials: shockSerials ?? this.shockSerials,
        lastReactions: lastReactions ?? const [],
        liveEvents: liveEvents ?? const [],
        nextStatusDue: nextStatusDue ?? this.nextStatusDue,
        awayRecap: awayRecap,
        lastRecap: lastRecap ?? this.lastRecap);
  }

  @override
  List<Object?> get props => [
        enemies,
        status,
        target,
        targetingSkill,
        attackTimers,
        nextAttackDamage,
        nextAttackResource,
        playerStatuses,
        playerStatusEnds,
        skillCooldowns,
        lastEnemyDamageTaken,
        enemyStatuses,
        enemyMarkers,
        playerMarkers,
        playerPotions,
        zoneClocks,
        canRigSelf,
        shockSerials,
        lastReactions,
        liveEvents,
        nextStatusDue,
        awayRecap,
        lastRecap,
      ];
}
