// What every status and marker is called, looks like and does, for the
// combat screens (vault: Combat Feedback, "Statuses"): the swatches under
// the player and on nameplates, the player sheet's "On you" section and the
// tap-to-explain line in the player and enemy sheets. A new status or
// marker needs an entry here; test/helpers/combat_effect_info_test.dart
// fails until it has one.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/mage_combat_hooks.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';

// Exposed and the Mage's own buffs have no element colour of their own.
const exposedColor = Color(0xffFFD166);
const arcaneSwatchColor = Color(0xffB98CFF);
const thawedColor = Color(0xffA8D8FF);
// Dormant Toxin: a darker Poison green than Poison itself.
const dormantToxinColor = Color(0xff5E9E1F);
const mudColor = Color(0xff8A6A44);
// Howling wind's off balance.
const windColor = Color(0xffA9BCCB);
// Resonance's crystal hum.
const crystalColor = Color(0xffB48CFF);
// Tomb of Whispers' grave-light: Risen and Deathless.
const graveColor = Color(0xff8E7CC3);
// The Eclipsed Citadel's dark sun: Condemn and Total Eclipse.
const eclipseColor = Color(0xff6B5B95);

// What [type] does, in a line or two.
String statusDescription(StatusEffectType type) => _statusDescriptions[type]!;

// What [type] does when an enemy has put it on the player, where that
// reads differently from the enemy-side text.
String playerStatusDescription(StatusEffectType type) {
  switch (type) {
    case StatusEffectType.slow:
      return 'Your skill cooldowns run at half speed while it lasts.';
    case StatusEffectType.burn:
      return 'Fire damage to you every 30 min for each stack. Up to 10 stacks; all wear off together.';
    case StatusEffectType.poison:
      return 'Poison damage to you every 30 min for each stack, and each stack makes your hits 2% weaker.';
    default:
      return statusDescription(type);
  }
}

const _statusDescriptions = {
  StatusEffectType.burn:
      'Fire damage every 30 min for each stack. Up to 10 stacks; all wear off together. Charged Burn can fuel a Thermal Shock.',
  StatusEffectType.slow:
      'Its attacks and cooldowns run slower. Charged Slow can fuel a Thermal Shock.',
  StatusEffectType.freeze:
      'Its attack timer stops and it takes 25% less damage. Up to 12h; when it ends it is Thawed.',
  StatusEffectType.weaknessFire:
      'Lowers Fire resist by the amount shown, so Fire hits and Burn do more.',
  StatusEffectType.shield:
      'Soaks damage before health. Shown on the health bar.',
  StatusEffectType.poison:
      'Poison damage every 30 min for each stack, and each stack makes its attacks 2% weaker. Up to 10 stacks (15 with Pandemic).',
  StatusEffectType.weaknessPoison:
      'Lowers Poison resist by the amount shown, so Poison hits and ticks do more.',
  StatusEffectType.weaknessIce:
      'Lowers Ice resist by the amount shown, so Ice hits do more.',
  StatusEffectType.weaknessPhysical:
      'Sunder: lowers Armor by the % shown, so Physical hits do more.',
  StatusEffectType.exposed:
      '+25% crit chance against it, and every ambush on it crits.',
  StatusEffectType.hoarfrostAegis:
      'An enemy whose hit lands on your Shield is Slowed.',
  StatusEffectType.cadence:
      'Alternating Fire and Ice casts builds a streak (up to 3); each step adds damage to every hit. Casting the same element twice resets it.',
  StatusEffectType.whiteout:
      'A storm you hold: every 3h it hits every enemy with Ice, harder against Slowed or Frozen ones.',
  StatusEffectType.ascendance:
      'Frostfire Ascendance: every Fire or Ice hit you cast also lands a part of the other element, which can react.',
  StatusEffectType.warCry: 'Adds its % to every hit you deal.',
  StatusEffectType.braced:
      'Your Shield is Braced: hits that land on it give +25% Rage. Ends with the Shield.',
  StatusEffectType.retaliate:
      'Each enemy attack on you strikes back for this share of its raw size, as Physical damage that ignores Armor.',
  StatusEffectType.challengersMark: 'Adds its % to every hit you deal.',
  StatusEffectType.sanguineRush: 'Your lifesteal is doubled.',
  StatusEffectType.momentum:
      'Each Opening you spend adds damage to every hit, up to 5 stacks. Lasts 12h from the latest.',
  StatusEffectType.frenziedRampage: 'Hits on you give double Rage.',
  StatusEffectType.battleTrance:
      'Immune to new Burn and Poison while it lasts.',
  StatusEffectType.frenzy:
      'Rage gained past a full bar becomes Frenzy stacks (up to 5), each adding damage to every hit.',
  StatusEffectType.aegisRebound: 'Your Shield regrows every hour.',
  StatusEffectType.unbreakable:
      'Retaliation strikes back for the whole raw hit, and your Shield regrows every hour.',
  StatusEffectType.rallyingBanner:
      'Every enemy that hits you is left Open twice.',
  StatusEffectType.shadowstep:
      'Two parts, each used once: the next enemy attack on you deals 50% less, and your next damaging cast gets extra crit chance. Ends when both are used.',
  StatusEffectType.vanish:
      'The next attack on you is softened, or misses entirely with Smoke and Mirrors (which also Exposes the attacker).',
  StatusEffectType.miasma:
      'Every enemy attack adds Poison stacks to the attacker.',
  StatusEffectType.vanishingAct: 'None of your hits pause the Shadow refill.',
  StatusEffectType.puppetMaster:
      'Every enemy attack is turned onto another enemy; a lone enemy hits itself at 50%.',
};

// What [type] does.
String markerDescription(CombatMarkerType type) => _markerDescriptions[type]!;

const _markerDescriptions = {
  CombatMarkerType.open:
      'Its attack left an Opening: your next cast hit on it spends one for the counter bonus. Lasts until it attacks again.',
  CombatMarkerType.rigged:
      'A trick waits on it and springs on its next attack, refilling Shadow.',
  CombatMarkerType.staggered:
      'Its attack was pushed back; it can\'t be pushed again until it attacks.',
  CombatMarkerType.thawed:
      'A Freeze just ended; it can\'t be Frozen again until it attacks.',
  CombatMarkerType.dormantToxin:
      'Ripens +1 an hour (up to 8). Your next cast hit on it bursts it into that many Poison stacks.',
  CombatMarkerType.lingeringCold:
      'Its first attack after its Freeze ends is weakened by the % shown.',
  CombatMarkerType.absoluteZero:
      'When its Freeze ends it shatters for Ice damage for every hour it was Frozen.',
  CombatMarkerType.rimeEternal:
      'When its Freeze ends it is left Slowed (charged).',
  CombatMarkerType.goaded:
      'Its pulled attack is weakened by the % shown. Rage still counts the full hit.',
  CombatMarkerType.relentless:
      'Your next Heavy Blow deals the extra % shown. Spent by it.',
  CombatMarkerType.challengerMark:
      'When its hit lands you gain Challenger\'s Mark.',
  CombatMarkerType.deadline:
      'Its lined-up attack gives the extra % Rage when it hits.',
  CombatMarkerType.undyingSpent:
      'Undying Rage has already saved you in this fight.',
  CombatMarkerType.payback:
      'Damage your Unbreakable Shield has absorbed, banked for Payback.',
  CombatMarkerType.rallied:
      'Its pulled attack gives double Rage and leaves a double Opening.',
  CombatMarkerType.turncoat:
      'It was hit by a Mirrored attack: its next attack also turns on the enemy that sent it.',
  CombatMarkerType.deadfall:
      'Snared low: your next ambush on it costs only the minimum Shadow.',
  CombatMarkerType.festering:
      'Its Poison weakens its attacks twice as much while this lasts.',
  CombatMarkerType.sprung:
      'A trick sprang on it recently: for 2h your hits on it don\'t pause the Shadow refill (Unseen).',
  CombatMarkerType.creeping:
      'Its Poison grows while you lurk (Creeping Venom).',
  CombatMarkerType.rearmed:
      'Its trick has re-armed once already; the next spring uses it up.',
  CombatMarkerType.neurotoxin: 'Its next attack is weakened by the % shown.',
  CombatMarkerType.deathMark:
      'Your next ambush on it hits as a Death Mark, until the mark runs out.',
  CombatMarkerType.plague:
      'Enemies of this quest enter later fights at max Poison while it lasts.',
  CombatMarkerType.plagued: 'It has already had its Plague.',
  CombatMarkerType.enraged:
      'Its hits deal the extra % shown, for the number of its attacks shown.',
  CombatMarkerType.moveHistory: 'Its recent attacks.',
  CombatMarkerType.dotCarry: 'Damage building up from ticks.',
  CombatMarkerType.breaksFired: 'Its breaks so far.',
  CombatMarkerType.nextMove: 'Its next move.',
  CombatMarkerType.castHits: 'Your casts that hit it since its last attack.',
  CombatMarkerType.pixieLight: 'Takes 50% less damage while a pixie lives.',
  CombatMarkerType.stuck:
      'Stuck in the mud: Slowed until its first attack, which lunges out at +50%.',
  CombatMarkerType.cauldron:
      'Ingredients in her cauldron. Witch\'s Brew deals 6 more and Poisons you 1 more stack for each. Every 10% of her health you take spills one.',
  CombatMarkerType.cauldronMark:
      'How much of her health has spilled her cauldron.',
  CombatMarkerType.stoneSkin:
      'Its current Armor. Each of your hits of 20 or more chips 5 off; each slinger hit on you packs 5 back on. It cracks at 50%.',
  CombatMarkerType.rockfall: 'When the next rocks fall.',
  CombatMarkerType.offBalance:
      'It hit you and is off balance until its next attack: retaliation, reflection and redirects against it deal 25% more.',
  CombatMarkerType.fallen: 'It has fallen.',
  CombatMarkerType.summons: 'How many allies it has called this fight.',
  CombatMarkerType.tide: 'When the tide turns.',
  CombatMarkerType.tideMark: 'What the tide has done to it.',
  CombatMarkerType.submerged:
      'Submerged: takes 50% less from your cast hits while a tentacle lives. Ticks, retaliation and redirects hit in full.',
  CombatMarkerType.regrowth: 'Arms waiting to regrow.',
  CombatMarkerType.resonance:
      'Each Resonance makes its next attack 15% harder; the attack spends them. Elemental hits of the same type as the last add one; a different type deals 25% more.',
  CombatMarkerType.lastHitType: 'The type of your last hit on it.',
  CombatMarkerType.mirrored: 'What it has reflected this fight.',
  CombatMarkerType.mirrorCharge:
      'Its next attack adds everything it has reflected.',
  CombatMarkerType.stripping:
      'Its next attacks (the number shown) strip your whole Shield before they land.',
  CombatMarkerType.snowstorm: 'When the next snowstorm blows.',
  CombatMarkerType.veil:
      'Hidden in the snow: your next cast on it does nothing at all, then the veil lifts.',
  CombatMarkerType.rimefrost:
      'Each Rimefrost makes your skill cooldowns 10% slower, on top of any Slow (never below a quarter speed). Fire hits or any hit of 10% of its health on the wyrm melt one.',
  CombatMarkerType.rimeShell: 'It has had its Rime Shell.',
  CombatMarkerType.returned: 'It has come back from death this fight.',
  CombatMarkerType.risen:
      'It came back from death. It won\'t again this fight, and it pays nothing the second time.',
  CombatMarkerType.grave: 'When it fell.',
  CombatMarkerType.raises: 'How many it has raised this fight.',
  CombatMarkerType.condemned: 'Every heal you receive is halved.',
  CombatMarkerType.eclipsed: 'Your damage reduction can\'t go above 50%.',
  CombatMarkerType.knelt: 'His guard has knelt: no more interception.',
  CombatMarkerType.abyss: 'When the abyss next pulls.',
  CombatMarkerType.split: 'It has split.',
  CombatMarkerType.heartbeat: 'How much faster it beats.',
  CombatMarkerType.adaptTally: 'What has hurt it most this phase.',
  CombatMarkerType.adapted:
      'Hardened against what hurt it most last phase: immune to that element, or Armor 300 against Physical. Its Pulse and Arterial Spray take that type.',
  CombatMarkerType.deathless:
      'While a thrall stands, it can\'t drop below its next break; damage past it is lost.',
  CombatMarkerType.temper:
      'Each Temper makes its hits 25% harder. An Ice hit or any hit of 20 or more vents 1; a Freeze vents all. Meltdown spends it.',
  CombatMarkerType.blessing:
      'A Shrine\'s blessing: it lasts the number of fights shown, counting down as each is won, and ends with the quest.',
};

const _warriorBuffs = {
  StatusEffectType.warCry,
  StatusEffectType.braced,
  StatusEffectType.retaliate,
  StatusEffectType.challengersMark,
  StatusEffectType.sanguineRush,
  StatusEffectType.momentum,
  StatusEffectType.frenziedRampage,
  StatusEffectType.battleTrance,
  StatusEffectType.frenzy,
  StatusEffectType.aegisRebound,
  StatusEffectType.unbreakable,
  StatusEffectType.rallyingBanner,
};

const _rogueBuffs = {
  StatusEffectType.shadowstep,
  StatusEffectType.vanish,
  StatusEffectType.vanishingAct,
  StatusEffectType.puppetMaster,
};

// A trick the Rogue rigged on themselves (Master of Tricks): it waits for
// the first enemy to attack the Rogue, not for the rigged one's attack.
String playerRiggedDescription(CombatMarker marker) {
  const first = 'The first enemy to attack you';
  switch (RogueTrick.fromStacks(marker.stacks)) {
    case RogueTrick.tripwire:
      return '$first hits at half damage and takes Physical damage. Springing it refills Shadow.';
    case RogueTrick.snare:
      return '$first hits at 75% and is Exposed for 8h. Springing it refills Shadow.';
    case RogueTrick.mirror:
      return "$first has its attack turned onto another enemy instead, refilling Shadow. With no other enemy left, it fizzles and the hit lands on you.";
    case RogueTrick.backfire:
      return '$first hits itself instead, at full size. Springing it refills Shadow.';
    case RogueTrick.smokeBomb:
      return '$first hits at half damage. Springing it refills Shadow.';
    case null:
      return 'A trick waits on you and springs on the first enemy to attack you, refilling Shadow.';
  }
}

// The swatch colour for [type]: its element's, else its class's.
Color statusSwatchColor(StatusEffectType type) {
  final element = type.color;
  if (element != null) return element;
  if (type == StatusEffectType.shield) return shieldColor;
  if (type == StatusEffectType.exposed) return exposedColor;
  if (type == StatusEffectType.miasma) return StatusEffectType.poison.color!;
  if (_warriorBuffs.contains(type)) return RAGE_COLOR;
  if (_rogueBuffs.contains(type)) return SHADOW_COLOR;
  return arcaneSwatchColor;
}

// A marker's swatch colour; null for bookkeeping markers swatches don't
// show (the sheets still list them).
Color? markerSwatchColor(CombatMarkerType type) {
  switch (type) {
    case CombatMarkerType.open:
      return openMarkerColor;
    case CombatMarkerType.staggered:
      return staggeredMarkerColor;
    case CombatMarkerType.thawed:
      return thawedColor;
    case CombatMarkerType.lingeringCold:
    case CombatMarkerType.absoluteZero:
    case CombatMarkerType.rimeEternal:
      return ICE_MOTE_COLOR;
    case CombatMarkerType.goaded:
      return goadedMarkerColor;
    case CombatMarkerType.challengerMark:
      return challengerMarkColor;
    case CombatMarkerType.deadline:
    case CombatMarkerType.rallied:
    case CombatMarkerType.relentless:
    case CombatMarkerType.payback:
    case CombatMarkerType.undyingSpent:
      return RAGE_COLOR;
    // A Rogue's trick: springing it refills Shadow. Turncoat and Deadfall
    // come from the Rogue's tricks too.
    case CombatMarkerType.rigged:
    case CombatMarkerType.turncoat:
    case CombatMarkerType.deadfall:
    case CombatMarkerType.deathMark:
      return SHADOW_COLOR;
    case CombatMarkerType.dormantToxin:
    case CombatMarkerType.festering:
    case CombatMarkerType.neurotoxin:
    case CombatMarkerType.plague:
      return dormantToxinColor;
    case CombatMarkerType.sprung:
    case CombatMarkerType.creeping:
    case CombatMarkerType.rearmed:
    case CombatMarkerType.plagued:
    case CombatMarkerType.moveHistory:
    case CombatMarkerType.dotCarry:
    case CombatMarkerType.breaksFired:
    case CombatMarkerType.nextMove:
    case CombatMarkerType.castHits:
    case CombatMarkerType.cauldronMark:
    case CombatMarkerType.rockfall:
    case CombatMarkerType.fallen:
    case CombatMarkerType.summons:
    case CombatMarkerType.tide:
    case CombatMarkerType.tideMark:
    case CombatMarkerType.regrowth:
    case CombatMarkerType.lastHitType:
    case CombatMarkerType.mirrored:
    case CombatMarkerType.snowstorm:
    case CombatMarkerType.rimeShell:
    case CombatMarkerType.returned:
    case CombatMarkerType.grave:
    case CombatMarkerType.raises:
    case CombatMarkerType.knelt:
    case CombatMarkerType.abyss:
    case CombatMarkerType.split:
    case CombatMarkerType.heartbeat:
    case CombatMarkerType.adaptTally:
      return null;
    case CombatMarkerType.adapted:
      return eclipseColor;
    case CombatMarkerType.condemned:
    case CombatMarkerType.eclipsed:
      return eclipseColor;
    case CombatMarkerType.risen:
    case CombatMarkerType.deathless:
      return graveColor;
    case CombatMarkerType.veil:
      return windColor;
    case CombatMarkerType.rimefrost:
      return thawedColor;
    case CombatMarkerType.resonance:
      return crystalColor;
    case CombatMarkerType.mirrorCharge:
    case CombatMarkerType.stripping:
      return HEALTH_COLOR;
    case CombatMarkerType.submerged:
      return thawedColor;
    case CombatMarkerType.offBalance:
      return windColor;
    case CombatMarkerType.stoneSkin:
      return mudColor;
    case CombatMarkerType.temper:
      return HEALTH_COLOR;
    case CombatMarkerType.stuck:
      return mudColor;
    case CombatMarkerType.cauldron:
      return dormantToxinColor;
    case CombatMarkerType.blessing:
    case CombatMarkerType.pixieLight:
      return GOLD_COLOR;
    case CombatMarkerType.enraged:
      return HEALTH_COLOR;
  }
}

// When a player or enemy status ends, from its timer: an expiry fires at
// its end; a DoT's tick timer holds the time it has left.
DateTime statusEndFrom(
        {required DateTime nextTriggerAt,
        required bool ticks,
        required DateTime segmentStartedAt,
        required int remainingWorkMs}) =>
    ticks
        ? segmentStartedAt.add(Duration(milliseconds: remainingWorkMs))
        : nextTriggerAt;

/// A passive changing the player's numbers right now, with no status of
/// its own (vault: Combat Feedback, "Active now").
class ActivePassive {
  final String label;
  final String description;
  final Color color;

  const ActivePassive(this.label, this.description, this.color);

  @override
  String toString() => 'ActivePassive($label)';
}

String _pct(double share) => '${(share * 100).round()}%';

// Every passive that applies right now. Pure.
List<ActivePassive> activePassives({
  required PlayerStatModifierStats stats,
  required int currentHealth,
  required int maxHealth,
  int rage = 0,
  int fireMotes = 0,
  int iceMotes = 0,
  DateTime? shadowFullSince,
  bool shielded = false,
  int burningEnemies = 0,
  bool anyEnemyControlled = false,
  required DateTime now,
}) {
  final found = <ActivePassive>[];
  final low = CombatService.lowHealthLine(currentHealth, maxHealth, stats);
  if (low > 0) {
    found.add(ActivePassive('Low health +${_pct(low)}',
        'Below half health: +${_pct(low)} damage (gloves).', HEALTH_COLOR));
  }
  final lust =
      CombatService.bloodlustLine(currentHealth, maxHealth, stats.bloodlustCap);
  if (lust > 0) {
    found.add(ActivePassive('Bloodlust +${_pct(lust)}',
        '+1% damage per 2% of health missing.', RAGE_COLOR));
  }
  if (stats.bloodthirstLifesteal > 0 &&
      currentHealth < maxHealth * CombatService.lowHealthThreshold) {
    found.add(ActivePassive(
        'Bloodthirst +${_pct(stats.bloodthirstLifesteal)} lifesteal',
        'Below half health your lifesteal rises.',
        RAGE_COLOR));
  }
  if (shielded && stats.fortressRetaliation > 0) {
    found.add(ActivePassive('Fortress +${_pct(stats.fortressRetaliation)}',
        'Retaliation hits harder while you hold a Shield.', RAGE_COLOR));
  }
  final wrath = WarriorCombatHooks.heldRageBonus(stats.smolderingWrath, rage);
  if (wrath > 0) {
    found.add(ActivePassive('Smoldering Wrath +${_pct(wrath)}',
        'Retaliation hits harder the more Rage you hold.', RAGE_COLOR));
  }
  final cold = WarriorCombatHooks.heldRageBonus(stats.coldFury, rage);
  if (cold > 0) {
    found.add(ActivePassive('Cold Fury +${_pct(cold)}',
        'The counter bonus grows with the Rage you hold.', RAGE_COLOR));
  }
  final depth =
      ShadowService.deepShadows(shadowFullSince, now, cap: stats.deepShadows);
  if (depth > 0) {
    found.add(ActivePassive(
        'Deep Shadows +${_pct(depth)}',
        'Your bar has sat full: the ambush bonus grows each hour.',
        SHADOW_COLOR));
  }
  final hearth =
      MageCombatHooks.hearthfireBonus(fireMotes, stats.hearthfirePerMote);
  if (hearth > 0) {
    found.add(ActivePassive('Hearthfire +${_pct(hearth)}',
        'Each banked Fire mote makes Burn tick harder.', FIRE_MOTE_COLOR));
  }
  final winter = MageCombatHooks.wintersHeartReduction(
      iceMotes, stats.wintersHeartPerMote);
  if (winter > 0) {
    found.add(ActivePassive("Winter's Heart −${_pct(winter)}",
        'Each banked Ice mote shrinks hits on you.', ICE_MOTE_COLOR));
  }
  final balance = CombatService.perfectBalanceBonus(
      fireMotes, iceMotes, stats.perfectBalanceDamage);
  if (balance > 0) {
    found.add(ActivePassive('Perfect Balance +${_pct(balance)}',
        'Equal Fire and Ice banked: every hit deals more.', arcaneSwatchColor));
  }
  final blazing = CombatService.blazingSpiritBonus(
      stats.burningEnemyFireDamage, max(0, burningEnemies));
  if (blazing > 0) {
    found.add(ActivePassive('Blazing Spirit +${_pct(blazing)}',
        'Fire hits deal more for each Burning enemy.', FIRE_MOTE_COLOR));
  }
  if (anyEnemyControlled && stats.controlledDamageReduction > 0) {
    found.add(ActivePassive(
        'Crystal Skin −${_pct(stats.controlledDamageReduction)}',
        'An enemy is Slowed or Frozen: hits on you shrink.',
        ICE_MOTE_COLOR));
  }
  return found;
}
