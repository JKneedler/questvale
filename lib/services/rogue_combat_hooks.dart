import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'package:collection/collection.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/backfire.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/death_mark.dart';
import 'package:questvale/data/skills/dormant_toxin.dart';
import 'package:questvale/data/skills/mirror.dart';
import 'package:questvale/data/skills/plague.dart';
import 'package:questvale/data/skills/puppet_master.dart';
import 'package:questvale/data/skills/shadowstep.dart';
import 'package:questvale/data/skills/snare.dart';
import 'package:questvale/data/skills/tripwire.dart';
import 'package:questvale/data/skills/vanish.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/services/status_effect_service.dart';

// The Rogue's event-driven rules (vault: Rogue skill tree):
// - Tricks: a Rigged enemy's next attack springs its trick, refilling +25
//   Shadow (plus Keen Eye's extra). Partial tricks (Tripwire half, Snare
//   75%) are already in the damage-reduction pool
//   (StatusEffectService.damageReductionSources); after the hit lands,
//   onPlayerHit clears the marker and does the rest (Tripwire's damage and
//   Caltrops, Snare's Exposed and Deadfall). Mirror turns the attack
//   instead (decideAttack): it hits a random other enemy, or fizzles onto
//   the Rogue with no Shadow when none is alive; Turncoat sends the hit
//   enemy's next attack back at the Mirrored one.
// - Self-buffs: Shadowstep (next hit −50%, next damaging cast +25% crit;
//   Fade gives Shadow when it softens a hit), Vanish (next hit −30%, or a
//   miss with Smoke and Mirrors, which Exposes the attacker), Miasma (each
//   enemy attack Poisons the attacker).
// - Dormant Toxin bursts on the Rogue's next cast hit (afterCastHit);
//   Ripe Venom adds Poison Weakness to a dose that ripened 4h or more.
// - Opportunist: +% on cast hits against enemies carrying a Rogue effect.
// - Tier 4: Creeping Venom grows Poison while lurking (catchUp); Overflow
//   re-arms a trick sprung at a full bar once; Vanishing Act keeps every
//   hit from pausing the refill; Smoke Bomb is a partial trick.
// - Tier 5: Death Mark's jumped mark (castHitOverride), Plague's later
//   fights (catchUp) and Black Death (onEnemyKilled), Puppet Master
//   (decideAttack) and Master of Tricks' self-trick, sprung by whichever
//   enemy attacks the Rogue first.
// - Tier 3: Backfire turns the attack on the attacker (Double Cross leaves
//   a free Tripwire); Spring sets tricks off now through springTrick (a
//   Mirror or Backfire by forcing the attack, at its share); Unseen keeps
//   hits on a recently sprung enemy from restarting the lurk.
// - The nameplate preview: the Shadow a rigged enemy's attack would give.
class RogueCombatHooks extends ClassCombatHooks {
  final Character character;
  final PlayerCombatStats playerCombatStats;
  // The Rogue's owned active skills by id, with level and Mastery.
  final Map<String, BaseActiveSkill> ownedSkills;

  RogueCombatHooks({
    required this.character,
    required this.playerCombatStats,
    required this.ownedSkills,
  });

  BaseActiveSkill? _owned(String skillId) => ownedSkills[skillId];

  bool _mastered(String skillId) => _owned(skillId)?.isMastered ?? false;

  // The Shadow a sprung trick refills: +25, plus Keen Eye's extra.
  int get trickRefill =>
      ShadowService.trickRefill +
      playerCombatStats.statModifierStats.trickRefill.round();

  // A sprung trick's raw damage for [trick] (Tripwire only so far): its
  // multiplier times the Rogue's Physical attack power as self-firing
  // damage, with Trick Damage % (Cunning) in the pool. Uses the Rogue's
  // skill level and stats at spring time.
  double springDamage(RogueTrick trick, {bool targetIsEliteOrBoss = false}) {
    if (trick != RogueTrick.tripwire) return 0;
    final owned = _owned(Tripwire.skillId);
    final multiplier =
        owned is Tripwire ? owned.springMultiplier : Tripwire.defaultMultiplier;
    return multiplier *
        playerCombatStats.attackPowerWith(DamageType.physical,
            source: DamageSource.selfFiring,
            targetIsEliteOrBoss: targetIsEliteOrBoss,
            extraLines: [playerCombatStats.statModifierStats.trickDamage]);
  }

  Future<StatusEffectInstance?> _buff(
          StatusEffectService statuses, StatusEffectType type) =>
      statuses.statusEffectRepository.getInstance(character.id, type);

  // Whether Shadowstep's defensive part is still unused. Pure.
  static bool defenceUnused(StatusEffectInstance? buff) =>
      buff != null && buff.stacks >= Shadowstep.defenceUnused;

  Future<void> _gainShadow(StatusEffectService statuses, int amount) async {
    if (amount <= 0) return;
    await ShadowService(characterRepository: statuses.characterRepository)
        .gain(character.id, amount);
  }

  @override
  Future<PlayerHitOutcome> onPlayerHit(
      CombatService combat, PlayerHitEvent event) async {
    final statuses = combat.statusEffectService;
    var heal = 0;
    var changed = false;

    // Shadowstep softened this hit: its defensive part is used. Fade
    // (its Mastery) puts the Rogue back in the shadows.
    final step = await _buff(statuses, StatusEffectType.shadowstep);
    if (defenceUnused(step)) {
      await _useShadowstepPart(statuses, step!, defence: true);
      if (_mastered(Shadowstep.skillId)) {
        await _gainShadow(statuses,
            _owned(Shadowstep.skillId)!.mastery.tokenStep(20, 40).round());
      }
    }
    // Vanish softened it.
    final vanish = await _buff(statuses, StatusEffectType.vanish);
    if (vanish != null && vanish.stacks == Vanish.softens) {
      await statuses.removeEffect(character.id, StatusEffectType.vanish);
    }

    // A partial trick on the attacker springs now that its attack landed
    // (Mirror and Backfire turned the attack in decideAttack instead).
    final attacker = event.attacker;
    final trick = await statuses.riggedTrick(attacker.id);
    if (trick != null && trick.sprungOnHit) {
      final marker =
          await statuses.getMarker(attacker.id, CombatMarkerType.rigged);
      final sprung = await springTrick(
          combat, attacker.id, trick, event.encounterId,
          extra: RogueTrick.extraOf(marker?.stacks ?? 0));
      heal += sprung.lifestealHeal;
      changed = changed || sprung.enemiesChanged;
    }
    // Master of Tricks: a partial trick on the Rogue springs on whichever
    // enemy hit them first.
    final selfTrick = await statuses.riggedTrick(character.id);
    if (selfTrick != null && selfTrick.sprungOnHit) {
      final marker =
          await statuses.getMarker(character.id, CombatMarkerType.rigged);
      final sprung = await springTrick(
          combat, attacker.id, selfTrick, event.encounterId,
          extra: RogueTrick.extraOf(marker?.stacks ?? 0),
          riggedOn: character.id);
      heal += sprung.lifestealHeal;
      changed = changed || sprung.enemiesChanged;
    }
    return PlayerHitOutcome(lifestealHeal: heal, enemiesChanged: changed);
  }

  // Sets off a partial [trick] (Tripwire, Snare) on [enemyId]: sprung by
  // its attack, or by Spring at [strength] (75% → 100%). Clears the marker,
  // marks the enemy as just sprung (Unseen), does the trick's effect and
  // refills Shadow. [extra] is the trick's own number (Double Cross's
  // Tripwire bonus %). [riggedOn] holds the marker when it isn't the enemy
  // (Master of Tricks: the Rogue).
  Future<PlayerHitOutcome> springTrick(CombatService combat, String enemyId,
      RogueTrick trick, String encounterId,
      {double strength = 1, int extra = 0, String? riggedOn}) async {
    final statuses = combat.statusEffectService;
    final holder = riggedOn ?? enemyId;
    CombatEvents.record(CombatEventKind.trickSprung,
        actorId: enemyId, targetId: holder, detail: trick.code);
    await statuses.clearMarker(holder, CombatMarkerType.rigged);
    await markSprung(statuses, enemyId);
    final enemy = await combat.enemyRepository.getEnemyById(enemyId);
    var heal = 0;
    var changed = false;
    if (enemy.currentHealth > 0) {
      switch (trick) {
        case RogueTrick.tripwire:
          final raw = springDamage(trick,
                  targetIsEliteOrBoss:
                      combat.enemyDataFor(enemy)?.role.isEliteOrBoss ?? false) *
              strength *
              (1 + extra / 100);
          if (raw > 0) {
            final result = await combat.applySelfFiringDamage(
              raw: raw,
              damageType: DamageType.physical,
              playerCombatStats: playerCombatStats,
              enemyId: enemyId,
              cause: CombatEventCause.trick,
              eventDetail: trick.code,
            );
            heal += result.lifestealHeal;
            changed = true;
            // Caltrops (Tripwire's Mastery): the wire also Poisons.
            if (!result.didKill && _mastered(Tripwire.skillId)) {
              final stacks =
                  _owned(Tripwire.skillId)!.mastery.tokenStep(3, 6) * strength;
              await BaseActiveSkill.poisonOn(
                  combat,
                  playerCombatStats,
                  await combat.enemyRepository.getEnemyById(enemyId),
                  encounterId,
                  stacks: stacks.round().clamp(1, 99).toInt());
            }
          }
          break;
        case RogueTrick.snare:
          await BaseActiveSkill.expose(combat, playerCombatStats, enemyId,
              encounterId, Snare.exposedFor * strength);
          // Deadfall (Snare's Mastery): caught low, the next ambush on it
          // costs only the minimum.
          final snare = _owned(Snare.skillId);
          final maxHealth = combat.enemyDataFor(enemy)?.health ?? 0;
          if (snare is Snare &&
              snare.isMastered &&
              maxHealth > 0 &&
              enemy.currentHealth < maxHealth * snare.deadfallThreshold) {
            await statuses.setMarker(enemyId, CombatMarkerType.deadfall);
          }
          break;
        // Smoke Bomb only halved the attack: springing it is the refill.
        case RogueTrick.smokeBomb:
        case RogueTrick.mirror:
        case RogueTrick.backfire:
          break;
      }
    }
    if (!await _rearm(statuses, holder, trick, extra: extra)) {
      await _gainShadow(statuses, trickRefill);
    }
    return PlayerHitOutcome(lifestealHeal: heal, enemiesChanged: changed);
  }

  // Overflow (Tier 4 passive): a trick that springs while the bar is full
  // re-arms once on that enemy instead of wasting its refill. True when it
  // re-armed (no Shadow is given: the bar is full anyway). A re-armed
  // trick that springs again is used up.
  Future<bool> _rearm(
      StatusEffectService statuses, String enemyId, RogueTrick trick,
      {int extra = 0}) async {
    if (await statuses.hasMarker(enemyId, CombatMarkerType.rearmed)) {
      await statuses.clearMarker(enemyId, CombatMarkerType.rearmed);
      return false;
    }
    if (playerCombatStats.statModifierStats.overflow <= 0) return false;
    if (enemyId != character.id) {
      final enemy = await statuses.enemyRepository.getEnemyById(enemyId);
      if (enemy.currentHealth <= 0) return false;
    }
    final bar =
        await ShadowService(characterRepository: statuses.characterRepository)
            .shadowOf(character.id);
    if (!bar.isFull) return false;
    await statuses.rig(enemyId, trick, extra: extra, rearmed: true);
    return true;
  }

  // Creeping Venom (Tier 4 passive): while the Rogue is lurking (the
  // refill isn't held by the lurk delay), every Poisoned enemy gains a
  // stack every [creepingVenom] hours, up to its cap. Lazy: each enemy's
  // creeping marker holds when it was last caught up (setAt) and the
  // minutes carried toward its next stack (stacks − 1). Run before every
  // reconcile and every cast, so the lurk only changes between catch-ups.
  @override
  Future<void> catchUp(CombatService combat, String encounterId) async {
    await _plagueArrivals(combat, encounterId);
    final hours = playerCombatStats.statModifierStats.creepingVenom;
    if (hours <= 0) return;
    final statuses = combat.statusEffectService;
    final now = Clock.now();
    final bar = await statuses.characterRepository.getRogueShadow(character.id);
    final lurkEnd = bar.lastAttackAt?.add(ShadowService.lurkDelay);
    for (final enemy in await combat.livingEnemies(encounterId)) {
      if (await statuses.poisonStacks(enemy.id) <= 0) {
        await statuses.clearMarker(enemy.id, CombatMarkerType.creeping);
        continue;
      }
      final marker =
          await statuses.getMarker(enemy.id, CombatMarkerType.creeping);
      final step = creep(
          lastAt: marker?.setAt ?? now,
          carriedMinutes: marker == null ? 0 : marker.stacks - 1,
          lurkEnd: lurkEnd,
          now: now,
          interval: Duration(minutes: (hours * 60).round()));
      if (step.stacks > 0) {
        await statuses.addDotStacks(
            enemy.id, StatusEffectType.poison, step.stacks,
            stackCap: playerCombatStats.poisonStackCap);
      }
      await statuses.setMarker(enemy.id, CombatMarkerType.creeping,
          stacks: step.carriedMinutes + 1, setAt: now);
    }
  }

  // The quest [encounterId] belongs to (null if it isn't saved).
  static Future<String?> questOf(
      StatusEffectService statuses, String encounterId) async {
    final rows = await statuses.db.query(Encounter.encounterTableName,
        columns: [Encounter.questIdColumnName],
        where: '${Encounter.idColumnName} = ?',
        whereArgs: [encounterId],
        limit: 1);
    return rows.isEmpty
        ? null
        : rows.first[Encounter.questIdColumnName] as String?;
  }

  // The Rogue's live Plague for the quest of [encounterId], or null.
  Future<CombatMarker?> activePlague(
      StatusEffectService statuses, String encounterId) async {
    final plague =
        await statuses.getMarker(character.id, CombatMarkerType.plague);
    final at = plague?.setAt;
    if (plague == null || at == null) return null;
    if (!Clock.now().isBefore(at.add(Duration(hours: plague.stacks)))) {
      return null;
    }
    return plague.refId == await questOf(statuses, encounterId) ? plague : null;
  }

  // Plague (Tier 5): while it lasts, enemies of a later fight of the quest
  // enter at max Poison, once each (caught up when the fight is first
  // reconciled).
  Future<void> _plagueArrivals(CombatService combat, String encounterId) async {
    final statuses = combat.statusEffectService;
    if (await activePlague(statuses, encounterId) == null) return;
    for (final enemy in await combat.livingEnemies(encounterId)) {
      if (await statuses.hasMarker(enemy.id, CombatMarkerType.plagued)) {
        continue;
      }
      await Plague.maxPoison(combat, playerCombatStats, enemy, encounterId);
    }
  }

  // Black Death (Plague's Mastery): while Plague lasts, an enemy that dies
  // Poisoned bursts, dealing its remaining Poison damage (every tick left)
  // at 50% → 100% to every other enemy, as Poison.
  @override
  Future<void> onEnemyKilled(StatusEffectService statuses, Enemy dead) async {
    final plague = _owned(Plague.skillId);
    if (plague is! Plague || !plague.isMastered) return;
    if (await activePlague(statuses, dead.encounterId) == null) return;
    final poison = await statuses.statusEffectRepository
        .getInstance(dead.id, StatusEffectType.poison);
    if (poison == null || poison.stacks <= 0) return;
    final timer = await statuses.scheduledTimerRepository.getTimerForOwner(
        StatusEffectService.timerOwnerId(dead.id, StatusEffectType.poison),
        ScheduledTimerKind.statusEffectTick);
    final raw = Plague.burst(
        stacks: poison.stacks,
        tickDamage: poison.magnitude,
        remaining: timer?.remainingAt(Clock.now()) ?? Duration.zero,
        share: plague.blackDeathShare);
    if (raw <= 0) return;
    final others = (await statuses.enemyRepository
            .getEnemiesByEncounterId(dead.encounterId))
        .where((e) => e.id != dead.id && e.currentHealth > 0)
        .toList();
    for (final enemy in others) {
      final resolved = await statuses.landPoisonBurst(enemy, raw);
      if (resolved.result.didKill) {
        await onEnemyKilled(statuses, resolved.updatedEnemy);
      }
    }
  }

  // Marked for Death (Death Mark's Mastery): an ambush on a marked enemy
  // hits as a Death Mark at a full bar and executes below 20%. Spends the
  // mark.
  @override
  Future<CastHitOverride?> castHitOverride(
      StatusEffectService statuses, Enemy enemy, SkillData skillData) async {
    if (!skillData.isAmbush || skillData.id == DeathMark.skillId) return null;
    final mark = await statuses.getMarker(enemy.id, CombatMarkerType.deathMark);
    if (mark == null) return null;
    await statuses.clearMarker(enemy.id, CombatMarkerType.deathMark);
    final deathMark = _owned(DeathMark.skillId);
    final at = mark.setAt;
    if (deathMark is! DeathMark ||
        at == null ||
        !Clock.now().isBefore(at.add(Duration(hours: mark.stacks)))) {
      return null;
    }
    return CastHitOverride(
        multiplier: deathMark.multiplierFor(100),
        executeBelow: DeathMark.executeBelow);
  }

  // Creeping Venom's step from [lastAt] to [now]: the lurking minutes
  // (after [lurkEnd]) plus [carriedMinutes], in whole [interval]s. Pure.
  static CreepStep creep(
      {required DateTime lastAt,
      required int carriedMinutes,
      required DateTime? lurkEnd,
      required DateTime now,
      required Duration interval}) {
    final from = lurkEnd != null && lurkEnd.isAfter(lastAt) ? lurkEnd : lastAt;
    final lurked = now.isAfter(from) ? now.difference(from).inMinutes : 0;
    final total = carriedMinutes + lurked;
    final every = interval.inMinutes;
    if (every <= 0) return const CreepStep(0, 0);
    return CreepStep(total ~/ every, total % every);
  }

  static const unseenWindow = Duration(hours: 2);

  // Marks [enemyId] as just sprung (Unseen's 2h window).
  static Future<void> markSprung(StatusEffectService statuses, String enemyId,
          {DateTime? now}) =>
      statuses.setMarker(enemyId, CombatMarkerType.sprung,
          setAt: now ?? Clock.now());

  // Whether a trick on [enemyId] sprang within Unseen's window.
  static Future<bool> recentlySprung(
      StatusEffectService statuses, String enemyId,
      {DateTime? now}) async {
    final marker = await statuses.getMarker(enemyId, CombatMarkerType.sprung);
    final at = marker?.setAt;
    return at != null && (now ?? Clock.now()).isBefore(at.add(unseenWindow));
  }

  // Unseen: an attacking cast whose every target had a trick spring in the
  // last 2h doesn't restart the lurk.
  // Vanishing Act (Smoke Bomb's Mastery): while it lasts, no hit does.
  @override
  Future<bool?> castRestartsLurk(StatusEffectService statuses,
      SkillData skillData, List<Enemy> targets) async {
    if (skillData.isAttack &&
        await _buff(statuses, StatusEffectType.vanishingAct) != null) {
      return false;
    }
    if (playerCombatStats.statModifierStats.unseen <= 0 ||
        !skillData.isAttack ||
        targets.isEmpty) {
      return null;
    }
    for (final target in targets) {
      if (!await recentlySprung(statuses, target.id)) return null;
    }
    return false;
  }

  // Miasma, Turncoat, Mirror and Smoke and Mirrors, before the attack
  // lands. Every outcome still counts as the attacker's attack.
  @override
  Future<EnemyAttackOutcome> decideAttack(CombatService combat,
      {required Enemy attacker,
      required EnemyAttackData attack,
      required List<Enemy> enemies,
      required String encounterId}) async {
    final statuses = combat.statusEffectService;

    // Miasma: every attack made inside the cloud Poisons the attacker.
    final miasma = await _buff(statuses, StatusEffectType.miasma);
    if (miasma != null && miasma.magnitude > 0) {
      await BaseActiveSkill.poisonOn(
          combat, playerCombatStats, attacker, encounterId,
          stacks: miasma.magnitude.round());
    }

    Future<void> redirect(Enemy target, {double share = 1}) =>
        combat.applyRedirectedAttack(
            attackerId: attacker.id,
            targetId: target.id,
            attack: attack,
            playerCombatStats: playerCombatStats,
            share: share);

    // Turncoat: this enemy was hit by a Mirrored attack, so this attack
    // goes back at the enemy that sent it (no Shadow: not a sprung trick).
    final turncoat =
        await statuses.getMarker(attacker.id, CombatMarkerType.turncoat);
    if (turncoat != null) {
      await statuses.clearMarker(attacker.id, CombatMarkerType.turncoat);
      final target = enemies.firstWhereOrNull((e) => e.id == turncoat.refId);
      final current = target == null
          ? null
          : await combat.enemyRepository.getEnemyById(target.id);
      if (current != null && current.currentHealth > 0) {
        await redirect(current, share: turncoat.stacks / 100);
        return EnemyAttackOutcome.redirected;
      }
    }

    // Mirror: the attack hits a random other living enemy instead; with
    // none left it fizzles (hits the Rogue, no Shadow). Backfire: it hits
    // the attacker itself. Set off by Spring, the marker's extra holds the
    // share of the attack.
    final trick = await statuses.riggedTrick(attacker.id);
    if (trick == RogueTrick.mirror || trick == RogueTrick.backfire) {
      final marker =
          await statuses.getMarker(attacker.id, CombatMarkerType.rigged);
      final extra = RogueTrick.extraOf(marker?.stacks ?? 0);
      final share = extra > 0 ? extra / 100 : 1.0;
      await statuses.clearMarker(attacker.id, CombatMarkerType.rigged);
      final living = <Enemy>[
        for (final e in enemies) await combat.enemyRepository.getEnemyById(e.id)
      ];
      final target = CombatService.pickRedirectTarget(
          attacker, living, combat.random,
          backfire: trick == RogueTrick.backfire);
      CombatEvents.record(
          target == null
              ? CombatEventKind.fizzled
              : CombatEventKind.trickSprung,
          actorId: attacker.id,
          targetId: attacker.id,
          detail: trick!.code);
      if (target != null) {
        await markSprung(statuses, attacker.id);
        await redirect(target, share: share);
        final rearmed = await _rearm(statuses, attacker.id, trick);
        if (!rearmed) await _gainShadow(statuses, trickRefill);
        final mirror = _owned(Mirror.skillId);
        final hit = await combat.enemyRepository.getEnemyById(target.id);
        if (trick == RogueTrick.mirror &&
            mirror is Mirror &&
            mirror.isMastered &&
            hit.currentHealth > 0) {
          await statuses.setMarker(hit.id, CombatMarkerType.turncoat,
              stacks: mirror.turncoatPercent, refId: attacker.id);
        }
        // Double Cross (Backfire's Mastery): left rigged with a free
        // Tripwire (a Tripwire never re-rigs).
        final backfire = _owned(Backfire.skillId);
        if (trick == RogueTrick.backfire &&
            !rearmed &&
            backfire is Backfire &&
            backfire.isMastered &&
            hit.currentHealth > 0) {
          await statuses.rig(hit.id, RogueTrick.tripwire,
              extra: backfire.doubleCrossBonus);
        }
        return EnemyAttackOutcome.redirected;
      }
    }

    Future<List<Enemy>> living() async => [
          for (final e in enemies)
            await combat.enemyRepository.getEnemyById(e.id)
        ];

    // Master of Tricks: a Mirror or Backfire the Rogue rigged on themselves
    // turns this attack (the first enemy to attack springs it).
    final selfTrick = await statuses.riggedTrick(character.id);
    if (selfTrick == RogueTrick.mirror || selfTrick == RogueTrick.backfire) {
      await statuses.clearMarker(character.id, CombatMarkerType.rigged);
      final target = CombatService.pickRedirectTarget(
          attacker, await living(), combat.random,
          backfire: selfTrick == RogueTrick.backfire);
      CombatEvents.record(
          target == null
              ? CombatEventKind.fizzled
              : CombatEventKind.trickSprung,
          actorId: attacker.id,
          targetId: character.id,
          detail: selfTrick!.code);
      if (target != null) {
        await markSprung(statuses, attacker.id);
        await redirect(target);
        if (!await _rearm(statuses, character.id, selfTrick)) {
          await _gainShadow(statuses, trickRefill);
        }
        return EnemyAttackOutcome.redirected;
      }
    }

    // Puppet Master (Tier 5 stance): every attack goes at another enemy
    // at random; a lone enemy hits itself at 50%. Not sprung tricks: no
    // Shadow, and Smoke and Mirrors is left for later.
    if (await _buff(statuses, StatusEffectType.puppetMaster) != null) {
      var target = CombatService.pickRedirectTarget(
          attacker, await living(), combat.random);
      var share = 1.0;
      if (target == null) {
        target = attacker;
        share = PuppetMaster.loneShare;
      }
      await redirect(target, share: share);
      // Strings Attached (its Mastery): the enemy hit is Exposed.
      final puppet = _owned(PuppetMaster.skillId);
      if (puppet is PuppetMaster &&
          puppet.isMastered &&
          (await combat.enemyRepository.getEnemyById(target.id)).currentHealth >
              0) {
        await BaseActiveSkill.expose(combat, playerCombatStats, target.id,
            encounterId, puppet.stringsAttached);
      }
      return EnemyAttackOutcome.redirected;
    }

    // Smoke and Mirrors (Vanish's Mastery): this attack misses, and the
    // attacker is Exposed.
    final vanish = await _buff(statuses, StatusEffectType.vanish);
    if (vanish != null && vanish.stacks == Vanish.misses) {
      await statuses.removeEffect(character.id, StatusEffectType.vanish);
      final owned = _owned(Vanish.skillId);
      await BaseActiveSkill.expose(
          combat,
          playerCombatStats,
          attacker.id,
          encounterId,
          owned is Vanish ? owned.exposeAfterMiss : const Duration(hours: 2));
      return EnemyAttackOutcome.missed;
    }
    return EnemyAttackOutcome.hit;
  }

  // Uses one part of Shadowstep; the buff ends when both are used.
  Future<void> _useShadowstepPart(
      StatusEffectService statuses, StatusEffectInstance buff,
      {bool defence = false, bool crit = false}) async {
    final stacks = defence ? 1 : buff.stacks;
    final magnitude = crit ? 0.0 : buff.magnitude;
    if (stacks < Shadowstep.defenceUnused && magnitude <= 0) {
      await statuses.removeEffect(character.id, StatusEffectType.shadowstep);
      return;
    }
    await statuses.statusEffectRepository
        .upsertInstance(buff.copyWith(stacks: stacks, magnitude: magnitude));
  }

  // Shadowstep's defensive part (−50%) and Vanish's (−30% → 40%), pooled
  // with the other damage-reduction sources.
  @override
  Future<List<double>> playerDamageReductionSources(
      StatusEffectService statuses) async {
    final step = await _buff(statuses, StatusEffectType.shadowstep);
    final vanish = await _buff(statuses, StatusEffectType.vanish);
    // Master of Tricks: a partial trick the Rogue rigged on themselves
    // weakens whichever attack springs it.
    final selfTrick = await statuses.riggedTrick(character.id);
    return [
      if (defenceUnused(step)) Shadowstep.damageReduction,
      if (vanish != null && vanish.stacks == Vanish.softens) vanish.magnitude,
      if (selfTrick != null && selfTrick.damageReduction > 0)
        selfTrick.damageReduction,
    ];
  }

  // Shadowstep's other part: the next damaging cast's hits get +25% crit
  // chance. Rigging a trick isn't a hit, so it doesn't use it.
  @override
  Future<double> takeCastCritBonus(StatusEffectService statuses,
      String casterId, SkillData skillData) async {
    if (skillData.category == SkillCategory.trick) return 0;
    final step = await _buff(statuses, StatusEffectType.shadowstep);
    if (step == null || step.magnitude <= 0) return 0;
    final bonus = step.magnitude;
    await _useShadowstepPart(statuses, step, crit: true);
    return bonus;
  }

  // Whether [enemyId] carries any of the Rogue's effects (Opportunist).
  static Future<bool> carriesRogueEffect(
      StatusEffectService statuses, String enemyId) async {
    for (final type in const [
      StatusEffectType.poison,
      StatusEffectType.weaknessPoison,
      StatusEffectType.exposed,
    ]) {
      if (await statuses.statusEffectRepository.getInstance(enemyId, type) !=
          null) {
        return true;
      }
    }
    return await statuses.hasMarker(enemyId, CombatMarkerType.rigged) ||
        await statuses.hasMarker(enemyId, CombatMarkerType.dormantToxin);
  }

  @override
  Future<List<double>> castHitLines(
      StatusEffectService statuses, Enemy enemy, SkillData skillData) async {
    final opportunist = playerCombatStats.statModifierStats.opportunistDamage;
    if (opportunist <= 0) return const [];
    return [if (await carriesRogueEffect(statuses, enemy.id)) opportunist];
  }

  // A cast hit bursts the target's Dormant Toxin into Poison stacks.
  @override
  Future<void> afterCastHit(CombatService combat, Enemy enemy,
          SkillData skillData, String encounterId) =>
      burstDormantToxin(combat, enemy, encounterId);

  // Bursts [enemy]'s Dormant Toxin, if it has one, into as many Poison
  // stacks as it has ripened (a cast hit, or Venom Storm).
  Future<void> burstDormantToxin(
      CombatService combat, Enemy enemy, String encounterId) async {
    final statuses = combat.statusEffectService;
    final dose =
        await statuses.getMarker(enemy.id, CombatMarkerType.dormantToxin);
    if (dose == null) return;
    await statuses.clearMarker(enemy.id, CombatMarkerType.dormantToxin);
    final now = Clock.now();
    final owned = _owned(DormantToxin.skillId);
    final toxin = owned is DormantToxin ? owned : null;
    await BaseActiveSkill.poisonOn(
        combat, playerCombatStats, enemy, encounterId,
        stacks: DormantToxin.ripened(dose, now),
        percentOfAttackPower: toxin?.percentPerStack ??
            BaseActiveSkill.poisonTickPercentOfAttackPower);
    // Ripe Venom (its Mastery): a dose that ripened 4h or more also
    // lowers Poison resist.
    if (toxin != null && toxin.isMastered && DormantToxin.isRipe(dose, now)) {
      await statuses.applyWeakness(
          targetId: enemy.id,
          encounterId: encounterId,
          damageType: DamageType.poison,
          amount: toxin.ripeWeakness,
          duration: DormantToxin.ripeWeaknessDuration,
          durationMultiplier: playerCombatStats.statusDurationMultiplier);
    }
  }

  // The nameplate preview: a rigged enemy's attack refills Shadow.
  @override
  Future<int?> resourcePreviewForAttack(
      StatusEffectService statuses, String characterId, int rawDamage,
      {String? attackerId}) async {
    if (attackerId == null) return null;
    return await statuses.riggedTrick(attackerId) == null ? null : trickRefill;
  }
}

// One Creeping Venom catch-up: stacks to add and minutes carried over.
class CreepStep {
  final int stacks;
  final int carriedMinutes;

  const CreepStep(this.stacks, this.carriedMinutes);
}
