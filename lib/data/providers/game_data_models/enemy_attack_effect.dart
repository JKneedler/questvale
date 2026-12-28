import 'package:questvale/helpers/shared_enums.dart';

// What an enemy attack can do besides its hit (vault: Combat Overview,
// "Attack effects"; decided 2026-12-28, C6). Read from an attack's optional
// "effects" list in the zone data, by name, so the order here is free.
enum EnemyAttackEffectKind {
  // Statuses on the player, landed with the hit (not on a miss, a redirect
  // or a block).
  burn,
  poison,
  // Slows the player's skill cooldowns.
  slow,
  weakness,
  // On the attacker itself, however the attack turned out.
  shield,
  enrage,
  // Heals every living enemy in the fight, itself included, by `amount`.
  heal,
  // Calls `count` of the zone's enemy `enemy` into the fight (up to
  // EnemyAttackSchedulingService.maxEnemiesInFight). Adds pay nothing.
  summon,
  // Removes `count` of the player's statuses from itself. Bosses and
  // mini-bosses only (B10: no generic cleansing).
  cleanse,
  // Pulls attacks forward to land within `hours` (C8, B11's timer pulls):
  // the enemy's own next attack ("target": "self", applied once it's
  // armed), or every living zone enemy `enemy`'s. Never later than it
  // was; a pull clears Stagger; a Frozen enemy isn't pulled.
  pull,
  // Strips `strength` of the player's Shield (0.5 half, rounded half to
  // even; 1 the whole) before the hit lands, only when it lands (C8,
  // Shattered Coast). Removed, not absorbed.
  strip,
  // The hit skips the player's Shield (Armor, resist, damage reduction
  // and Block still apply; the Shield stays).
  ignoreShield,
  // The enemy vanishes into the snow: the next cast on it does nothing at
  // all (the Pale Stalker's Snow Veil).
  veil,
  // Puts `stacks` Rimefrost on the player (the Rimewyrm), with the hit.
  rimefrost,
  // Every skill on cooldown gets `hours` more cooldown left (Avalanche),
  // with the hit.
  bury,
  // Brings up to `count` fallen enemies back at `strength` of their max
  // health (Tomb of Whispers; EnemyAttackSchedulingService.raise). With
  // `enemy`, only that zone enemy (its own guards), at most `limit` a
  // fight, outside the one-return rule; without, the most recently fallen
  // that haven't returned yet. If none rises, it Shields itself `amount`
  // for `hours` instead.
  raise,
  // On the player for `hours`, with the hit: Condemned halves every heal
  // they receive (the Inquisitor's Condemn).
  condemn,
  // On the player for `hours`, with the hit: their damage-reduction cap
  // drops to 50% (the Eclipsed King's Total Eclipse).
  darken,
  // The hit skips the player's damage-reduction pool (the Heart's
  // Heartstop); Armor, resist, Block and Shield still apply.
  ignoreReduction,
  // With the hit: ends the player's self-buff with the most clock time
  // left, as if it ran out (the Herald's Unmake).
  unmake,
  // Eats a living zone enemy `enemy` beside it, then Enrages by
  // `strength` for `attacks` (the Herald's Devour); no Enrage if none.
  devour;

  bool get onPlayer =>
      this == burn ||
      this == poison ||
      this == slow ||
      this == weakness ||
      this == rimefrost ||
      this == bury ||
      this == condemn ||
      this == darken ||
      this == unmake;
}

class EnemyAttackEffect {
  final EnemyAttackEffectKind kind;
  // The chance it happens on each use, 0–1.
  final double chance;
  // How long it lasts, in hours (statuses and Shield).
  final double hours;
  // Burn/Poison: stacks added.
  final int stacks;
  // Shield: how much it absorbs. Heal: how much. Burn/Poison (legacy):
  // damage per stack per tick, when [total] isn't given.
  final int amount;
  // Burn/Poison: the whole DoT's damage over [hours], all stacks together
  // (vault: Combat Formulas, "Enemy DoT riders": "Poison, 1 stack: 4 over
  // 8h"). Spread over its 30-minute ticks, fractions carried. 0 = use
  // [amount] per stack per tick.
  final double total;
  // Weakness, as a fraction: resist points ÷ 100 for Fire/Poison (0.25 =
  // −25), or the share of Armor for Physical (Sunder). Enrage: the +%
  // damage (0.5 = +50%).
  final double strength;
  // Weakness: which damage type it weakens the player to.
  final DamageType? damageType;
  // Enrage: how many of the enemy's next attacks it lasts.
  final int attacks;
  // Summon: the zone enemy's id.
  final String? enemy;
  // Summon: how many come; Cleanse: how many statuses go.
  final int count;
  // Who it's for, when the kind has a choice: Heal heals every living
  // enemy ("all", the default), only the healer ("self") or the fight's
  // final boss ("boss"); Shield shields the attacker ("self", the default)
  // or every living enemy ("all"); Pull pulls the attacker's own next
  // attack ("self") or its allies'. Null: the kind's default.
  final String? target;

  String get healTarget => target ?? 'all';
  String get shieldTarget => target ?? 'self';

  // Applies only when this holds as the attack lands: "playerBurning"
  // (Cinderback's Eruption: you were already Burning). Null: always.
  final String? condition;

  // Summon: the most this enemy may call in one fight, all its summons
  // counted (Greymane's Howl: 2). 0: no limit beyond the fight's cap.
  final int limit;

  const EnemyAttackEffect({
    required this.kind,
    this.chance = 1,
    this.hours = 0,
    this.stacks = 1,
    this.amount = 0,
    this.total = 0,
    this.strength = 0,
    this.damageType,
    this.attacks = 0,
    this.enemy,
    this.count = 1,
    this.target,
    this.condition,
    this.limit = 0,
  });

  Duration get duration =>
      Duration(milliseconds: (hours * Duration.millisecondsPerHour).round());

  // Burn/Poison: each stack's damage per tick, before the player's
  // resist: [total] spread over the ticks in [hours] (one every
  // [tickInterval]), or the legacy [amount].
  double tickDamagePerStack(Duration tickInterval) {
    if (total <= 0) return amount.toDouble();
    final ticks = duration.inMilliseconds / tickInterval.inMilliseconds;
    if (ticks <= 0 || stacks <= 0) return 0;
    return total / stacks / ticks;
  }

  factory EnemyAttackEffect.fromJson(Map<String, dynamic> json) =>
      EnemyAttackEffect(
        kind: EnemyAttackEffectKind.values.byName(json['type'] as String),
        chance: (json['chance'] as num?)?.toDouble() ?? 1,
        hours: (json['hours'] as num?)?.toDouble() ?? 0,
        stacks: (json['stacks'] as int?) ?? 1,
        amount: (json['amount'] as int?) ?? 0,
        total: (json['total'] as num?)?.toDouble() ?? 0,
        strength: (json['strength'] as num?)?.toDouble() ?? 0,
        damageType: json['damageType'] == null
            ? null
            : DamageType.values[json['damageType'] as int],
        attacks: (json['attacks'] as int?) ?? 0,
        enemy: json['enemy'] as String?,
        count: (json['count'] as int?) ?? 1,
        target: json['target'] as String?,
        condition: json['if'] as String?,
        limit: (json['limit'] as int?) ?? 0,
      );

  // An Elite's copy: tick damage, Shield and heals grow with its hits.
  EnemyAttackEffect scaled(double factor) => EnemyAttackEffect(
        kind: kind,
        chance: chance,
        hours: hours,
        stacks: stacks,
        amount: (amount * factor).round(),
        total: total * factor,
        strength: strength,
        damageType: damageType,
        attacks: attacks,
        enemy: enemy,
        count: count,
        target: target,
        condition: condition,
        limit: limit,
      );

  // One short line for the enemy sheet ("Poisons you: 2 stacks, 6h").
  String get summary {
    final h = _hours(hours);
    final chancePart = chance < 1 ? ' (${(chance * 100).round()}%)' : '';
    switch (kind) {
      case EnemyAttackEffectKind.burn:
        return 'Burns you: ${_dotPart(h)}$chancePart';
      case EnemyAttackEffectKind.poison:
        return 'Poisons you: ${_dotPart(h)}$chancePart';
      case EnemyAttackEffectKind.slow:
        return 'Slows your cooldowns for $h$chancePart';
      case EnemyAttackEffectKind.weakness:
        final type = damageType ?? DamageType.physical;
        final what = type == DamageType.physical
            ? '−${(strength * 100).round()}% Armor'
            : '−${(strength * 100).round()} ${type.label} resist';
        return 'Weakens you: $what, $h$chancePart';
      case EnemyAttackEffectKind.shield:
        final shielded = shieldTarget == 'all'
            ? 'every enemy'
            : shieldTarget == 'others'
                ? 'every other enemy'
                : 'itself';
        final when =
            condition == 'playerBurning' ? ' if you\'re already Burning' : '';
        final size = strength > 0
            ? '${(strength * 100).round()}% of ${shieldTarget == 'self' ? 'its' : 'their'} health'
            : '$amount';
        return 'Shields ${enemy != null && shieldTarget != 'self' ? 'its guards' : shielded} for $size, $h$when$chancePart';
      case EnemyAttackEffectKind.enrage:
        if (target == 'others') {
          return 'Enrages every other enemy: +${(strength * 100).round()}% '
              'damage for $attacks ${attacks == 1 ? 'attack' : 'attacks'}$chancePart';
        }
        return 'Enrages: +${(strength * 100).round()}% damage for $attacks '
            '${attacks == 1 ? 'attack' : 'attacks'}$chancePart';
      case EnemyAttackEffectKind.heal:
        if (healTarget == 'mostHurt') {
          return 'Heals its most-hurt ally ${(strength * 100).round()}% of its health$chancePart';
        }
        if (strength > 0) {
          final pct = '${(strength * 100).round()}%';
          return healTarget == 'self'
              ? 'Heals itself $pct of its health$chancePart'
              : 'Heals every enemy $pct of its health$chancePart';
        }
        final who = healTarget == 'self'
            ? 'itself'
            : healTarget == 'boss'
                ? 'its boss'
                : 'every enemy';
        return 'Heals $who for $amount$chancePart';
      case EnemyAttackEffectKind.summon:
        final most = limit > 0 ? ' (at most $limit a fight)' : '';
        return 'Calls ${count == 1 ? 'an ally' : '$count allies'} into the fight$most$chancePart';
      case EnemyAttackEffectKind.cleanse:
        if (target == 'everything') {
          return 'Shakes off every status and mark you put on it$chancePart';
        }
        return 'Shakes off ${count == 1 ? 'one of your statuses' : '$count of your statuses'}$chancePart';
      case EnemyAttackEffectKind.pull:
        final whose =
            target == 'self' ? 'its next attack' : 'its allies\' next attacks';
        return 'Pulls $whose to land in $h$chancePart';
      case EnemyAttackEffectKind.strip:
        return strength >= 1
            ? 'Strips your whole Shield before the hit'
            : 'Strips ${(strength * 100).round()}% of your Shield before the hit';
      case EnemyAttackEffectKind.ignoreShield:
        return 'Ignores your Shield';
      case EnemyAttackEffectKind.veil:
        return 'Vanishes: your next cast on it does nothing';
      case EnemyAttackEffectKind.rimefrost:
        return 'Puts $stacks Rimefrost on you';
      case EnemyAttackEffectKind.bury:
        return 'Every skill on cooldown gets $h more';
      case EnemyAttackEffectKind.ignoreReduction:
        return 'Ignores your damage reduction';
      case EnemyAttackEffectKind.unmake:
        return 'Ends the self-buff of yours with the most time left$chancePart';
      case EnemyAttackEffectKind.devour:
        return 'Eats an ally beside it, then Enrages: +${(strength * 100).round()}% for $attacks attacks$chancePart';
      case EnemyAttackEffectKind.condemn:
        return 'Condemns you: every heal you receive is halved, $h$chancePart';
      case EnemyAttackEffectKind.darken:
        return 'Your damage reduction can\'t go above 50%, $h$chancePart';
      case EnemyAttackEffectKind.raise:
        final share = strength >= 1
            ? 'full health'
            : '${(strength * 100).round()}% health';
        final who = enemy != null
            ? (count == 1 ? 'a fallen guard' : 'its fallen guards')
            : (count == 1 ? 'the last enemy to fall' : 'every fallen enemy');
        final most = limit > 0 ? ' (at most $limit a fight)' : '';
        final otherwise =
            amount > 0 ? '; if none, Shields itself for $amount' : '';
        return 'Raises $who at $share$most$otherwise$chancePart';
    }
  }

  // "1 stack, 4 over 8h", or "2 stacks, 6h" for a legacy DoT.
  String _dotPart(String h) {
    final stackPart = '$stacks ${stacks == 1 ? 'stack' : 'stacks'}';
    if (total <= 0) return '$stackPart, $h';
    final t = total == total.roundToDouble() ? '${total.round()}' : '$total';
    return '$stackPart, $t over $h';
  }

  static String _hours(double hours) {
    if (hours >= 1 && hours == hours.roundToDouble()) {
      return '${hours.round()}h';
    }
    if (hours < 1) return '${(hours * 60).round()}m';
    return '${hours}h';
  }
}
