import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';

// Markers (vault: Status Effects, Four Kinds of Combat Effect, B10): no
// clock, at most one of each per holder, set by one event and cleared by
// another. Status rules (Status Duration gear, Tenacity, cleanses) never
// touch them.
enum CombatMarkerType {
  // Warrior: set by an enemy's attack that hits, spent by a cast hit
  // (stacks to 2–3 at Warrior Tier 5). Not clearedByOwnAttack: reconcile
  // clears it as the attack starts, so the same attack can leave a new one.
  open,
  // Rogue: set by a trick skill, sprung by the enemy's attack. Stacks
  // hold which trick it is (RogueTrick.code), not a count: one trick per
  // enemy, and rigging again replaces it.
  rigged,
  // Set by a push-back; cleared when the enemy attacks. While Staggered
  // the enemy can't be pushed back again.
  staggered,
  // Set when a Freeze ends; cleared when the enemy attacks. While Thawed
  // the enemy can't be Frozen again.
  thawed,
  // Rogue (Dormant Toxin, Tier 2): planted with stacks 1 at setAt; ripens
  // +1 per hour up to 8 (computed from setAt, DormantToxin.ripened). The
  // Rogue's next cast hit on the holder bursts it into Poison stacks.
  dormantToxin,
  // Mage (Ice Spike's Mastery, Lingering Cold; appended by C10): set when
  // the Mastered Ice Spike Freezes an enemy, so its first attack after the
  // Freeze ends is weakened. Stacks hold the weakening in percent (50–80);
  // cleared when the enemy attacks.
  lingeringCold,
  // Mage (Absolute Zero, Tier 5): set on each enemy it Freezes. When that
  // Freeze ends the enemy shatters for stacks (raw Ice damage per hour it
  // was Frozen) × hours. Cleared by the shatter.
  absoluteZero,
  // Mage (Rime Eternal, Tier 5 passive): set when the Mage Freezes an
  // enemy; when the Freeze ends the enemy is left Slowed (charged).
  rimeEternal,
  // Warrior (Goad, Provoke's Mastery; appended by C7): the pulled attack
  // is weakened by stacks %. Rage still counts its full size. Cleared when
  // the enemy attacks.
  goaded,
  // Warrior (Relentless, Heavy Blow's Mastery), on the player: the next
  // Heavy Blow after a kill reset deals +stacks % damage. Spent by it.
  relentless,
  // Warrior (Challenger's Mark, Challenge's Mastery): when this enemy's
  // hit lands the Warrior gains Challenger's Mark (stacks = its +%).
  // Cleared when the enemy attacks.
  challengerMark,
  // Warrior (Deadline, Hold the Line's Mastery): this attack was lined up
  // with the others; when it hits it gives +stacks % Rage. Cleared when the
  // enemy attacks.
  deadline,
  // Warrior (Undying Rage, Tier 5 passive), on the player: Unyielding has
  // saved the Warrior in this fight. Player markers clear with the fight.
  undyingSpent,
  // Warrior (Payback, Unbreakable's Mastery), on the player: stacks = the
  // damage the stance's Shield absorbed so far.
  payback,
  // Warrior (Call to Arms, Tier 5): this pulled attack gives double Rage
  // and leaves a double Opening. Cleared when the enemy attacks.
  rallied,
  // Rogue (Turncoat, Mirror's Mastery; appended by C11): this enemy was
  // hit by a Mirrored attack, so its next attack also goes at the enemy
  // in refId, at stacks % of its size. Cleared when the enemy attacks.
  turncoat,
  // Rogue (Deadfall, Snare's Mastery): this enemy was Snared low; the
  // Rogue's next ambush on it costs only the minimum Shadow. Spent by it.
  deadfall,
  // Rogue (Fester, Tier 3): this enemy's Poison festers until setAt +
  // stacks hours: its attack weakening doubles for that time.
  festering,
  // Rogue (Unseen, Tier 3 passive): a trick on this enemy sprang at setAt.
  // For 2h after, the Rogue's hits on it don't pause the Shadow refill.
  sprung,
  // Rogue (Creeping Venom, Tier 4 passive): this enemy's Poison creeps.
  // setAt = when it was last caught up; stacks = minutes of lurking
  // carried toward the next stack.
  creeping,
  // Rogue (Overflow, Tier 4 passive): this enemy's trick has already
  // re-armed once; the next spring uses it up.
  rearmed,
  // Rogue (Neurotoxin, Venom Storm's Mastery): this enemy's next attack is
  // weakened by stacks %. Cleared when it attacks.
  neurotoxin,
  // Rogue (Marked for Death, Death Mark's Mastery): the Rogue's next
  // ambush on this enemy before setAt + stacks hours counts as a Death
  // Mark. Spent by it.
  deathMark,
  // Rogue (Plague, Tier 5; on the Rogue): enemies of the quest in refId
  // enter later fights at max Poison until setAt + stacks hours.
  plague,
  // Rogue (Plague): this enemy has had its Plague (so a later catch-up
  // doesn't max its Poison again).
  plagued,
  // A Shrine's blessing on the player (appended by C6): refId = the
  // ShrineBlessing's name, stacks = fights left. Counted down as each
  // fight is won; outlives the fight, ends with the quest.
  blessing,
  // An enemy's Enrage (appended by C6, an attack effect): its hits deal
  // +refId % for its next `stacks` attacks; each of its attacks spends one.
  enraged,
  // An enemy's recent attacks, most recent first, as names joined by
  // EnemyMoveHistory.separator in refId (appended by C6): the move gap
  // reads it. Bookkeeping, never shown.
  moveHistory,
  // The fraction of a point an enemy DoT's ticks have built up on the
  // player and not yet dealt, per DoT, in refId ("burn=0.25;poison=0.5")
  // (appended by C8): enemy DoTs are a total over a duration, with no
  // minimum-1 tick (vault: Combat Formulas, "Enemy DoT riders").
  // Bookkeeping, never shown.
  dotCarry,
  // A boss's breaks already fired this fight (appended by C8): stacks =
  // how many of its EnemyData.breaks, highest first. Bookkeeping.
  breaksFired,
  // The move an enemy's next armed attack will be (appended by C8), by
  // name in refId: set by a trait or a break for an attack not armed yet.
  // Bookkeeping.
  nextMove,
  // How many of the player's casts have hit this enemy since its last
  // attack (appended by C8; a cast counts once, however many hits): read
  // by traits such as Old Tusk's Riled. Bookkeeping.
  castHits,
  // The Crystal Spriggan's Pixie light (appended by C8): it takes 50% less
  // damage from everything while any pixie lives (kept in step by
  // resolveFightRules).
  pixieLight,
  // Sucking mud (Ashfen Marsh, appended by C8): the enemy started the
  // fight stuck, Slowed until its first attack, which lunges at +50%.
  // setAt = when the Stuck Slow would run out, so ending Stuck removes only
  // that Slow, not one the player put on it since.
  stuck,
  // The Bog Hag's Cauldron (appended by C8): stacks = ingredients, up to
  // 4, read by Witch's Brew.
  cauldron,
  // How many tenths of its max health the Bog Hag is down, in refId, as of
  // the last time her Cauldron spilled (appended by C8). Bookkeeping.
  cauldronMark,
  // Granitemaw's Stone skin (appended by C8): its current Armor in refId
  // (StatusEffectService.liveArmor reads it).
  stoneSkin,
  // Rockfall's zone clock, on the player (appended by C8): refId =
  // "{clock start ms};{falls counted}". Lasts the quest. Bookkeeping.
  rockfall,
  // Forgeheart's Temper (appended by C8): stacks, up to 3; each makes its
  // hits +25%.
  temper,
  // Howling wind (Howling Steppe, appended by C8): the enemy hit you and
  // is off balance until its next attack; retaliation, reflection and
  // redirects against it deal +25%.
  offBalance,
  // On a fallen enemy once its death has been answered (Pack lunges,
  // Alpha's Fury; appended by C8). Bookkeeping.
  fallen,
  // How many enemies this one has summoned this fight (a summon's limit;
  // appended by C8). Bookkeeping.
  summons,
  // Tide's zone clock, on the player (Shattered Coast, appended by C8):
  // refId = the clock's start in ms (high tide first). Lasts the quest.
  // Bookkeeping.
  tide,
  // On an enemy: the tide phase it last got its due for, and the tide
  // Shield it was given then, in refId "{phase};{amount}". Bookkeeping.
  tideMark,
  // The Kraken is Submerged while a tentacle lives: −50% from cast hits.
  // refId = the companion's zone id, checked live.
  submerged,
  // Tentacles waiting to regrow after the Kraken's next attack (stacks).
  // Bookkeeping.
  regrowth,
  // Resonance (Obsidian Depths, appended by C8): stacks (max 3), each
  // +15% to the enemy's next attack, which spends them.
  resonance,
  // The damage type of the last cast hit on this enemy, by index, in
  // refId (Resonance). Bookkeeping.
  lastHitType,
  // Everything the Obsidian Colossus has reflected this fight (stacks).
  // Bookkeeping.
  mirrored,
  // Reflected damage its next attack adds (First Plate Falls; stacks).
  mirrorCharge,
  // Its next attacks (stacks) strip your whole Shield (Heart Exposed).
  stripping,
  // Snowstorm's zone clock, on the player (Frostbound Expanse, appended
  // by C8): refId = "{clock start ms};{storms counted}". Lasts the quest.
  // Bookkeeping.
  snowstorm,
  // The Pale Stalker's Snow Veil: the next cast on it does nothing.
  veil,
  // Rimefrost on the player (the Rimewyrm): stacks, up to 5, each making
  // skill cooldowns 10% slower.
  rimefrost,
  // The Rimewyrm has had its opening Rime Shell. Bookkeeping.
  rimeShell,
  // Tomb of Whispers (appended by C8). It has come back from death once
  // this fight (Rise, Raise or Toll the Bell): no second return.
  // Bookkeeping; kept when a return wipes its other markers.
  returned,
  // Shown on an enemy that came back (a Risen chip).
  risen,
  // When it fell (setAt), so a Raise finds the most recently fallen.
  // Bookkeeping.
  grave,
  // How many raises this enemy has made this fight (stacks; Raise Dead's
  // limit). Bookkeeping.
  raises,
  // The Hollow Lich can't drop below its next break while a thrall
  // stands (a Deathless chip).
  deathless,
  // Eclipsed Citadel. On the player: the Inquisitor's Condemn halves every
  // heal they receive (stacks = hours, from setAt).
  condemned,
  // On the player: Total Eclipse drops their damage-reduction cap to 50%
  // (stacks = hours, from setAt).
  eclipsed,
  // On the Eclipsed King: his Kingsguard have knelt, so they no longer
  // intercept. Bookkeeping.
  knelt,
  // Heart of the Abyss. The Abyssal pull's zone clock, on the player:
  // refId = "{clock start ms};{pulls counted}". Lasts the quest.
  // Bookkeeping.
  abyss,
  // A Hollow Echo has split into its fragment. Bookkeeping.
  split,
  // The Heart's Heartbeat: stacks = hours its next countdown is shortened
  // by (up to 3). Bookkeeping.
  heartbeat,
  // The Heart's damage tally this phase, by type: refId =
  // "{physical};{fire};{ice};{poison}". Bookkeeping.
  adaptTally,
  // What the Heart has hardened against: stacks = DamageType index + 1.
  adapted;

  // Player markers that last the quest rather than the fight: the room
  // cleanup between encounters keeps them, and they're cleared when the
  // quest ends (StatusEffectService.clearQuestMarkers).
  bool get outlivesFight =>
      this == CombatMarkerType.plague ||
      this == CombatMarkerType.blessing ||
      this == CombatMarkerType.rockfall ||
      this == CombatMarkerType.tide ||
      this == CombatMarkerType.snowstorm ||
      this == CombatMarkerType.abyss;

  // Markers a class can spend: they work on the charged idea (present =
  // charged; spending removes one stack).
  bool get isChargeLike =>
      this == CombatMarkerType.open || this == CombatMarkerType.rigged;

  // Cleared whenever the holder makes an attack, however that attack
  // turns out (B10: redirected, missed or forced attacks still count).
  bool get clearedByOwnAttack =>
      this == CombatMarkerType.staggered ||
      this == CombatMarkerType.thawed ||
      this == CombatMarkerType.lingeringCold ||
      this == CombatMarkerType.goaded ||
      this == CombatMarkerType.challengerMark ||
      this == CombatMarkerType.deadline ||
      this == CombatMarkerType.rallied ||
      this == CombatMarkerType.turncoat ||
      this == CombatMarkerType.neurotoxin ||
      this == CombatMarkerType.castHits ||
      this == CombatMarkerType.stuck ||
      this == CombatMarkerType.resonance;

  // The most stacks a marker holds by default.
  int get maxStacks {
    switch (this) {
      case CombatMarkerType.dormantToxin:
        return 8;
      case CombatMarkerType.rigged:
        return RogueTrick.maxCode;
      // Ironclad Opening leaves 2; Master of the Field (Tier 5) up to 3.
      case CombatMarkerType.open:
        return 3;
      case CombatMarkerType.lingeringCold:
      case CombatMarkerType.goaded:
      case CombatMarkerType.turncoat:
      case CombatMarkerType.festering:
      case CombatMarkerType.neurotoxin:
      case CombatMarkerType.deathMark:
      case CombatMarkerType.plague:
      case CombatMarkerType.relentless:
      case CombatMarkerType.challengerMark:
      case CombatMarkerType.deadline:
      case CombatMarkerType.blessing:
      case CombatMarkerType.enraged:
      case CombatMarkerType.breaksFired:
      case CombatMarkerType.castHits:
      case CombatMarkerType.summons:
      case CombatMarkerType.regrowth:
      case CombatMarkerType.raises:
      case CombatMarkerType.condemned:
      case CombatMarkerType.eclipsed:
        return 100;
      case CombatMarkerType.cauldron:
        return 4;
      case CombatMarkerType.temper:
      case CombatMarkerType.resonance:
        return 3;
      case CombatMarkerType.stripping:
        return 2;
      case CombatMarkerType.heartbeat:
        return 3;
      case CombatMarkerType.adapted:
        return 4;
      case CombatMarkerType.rimefrost:
        return 5;
      case CombatMarkerType.mirrored:
      case CombatMarkerType.mirrorCharge:
        return 1 << 30;
      case CombatMarkerType.absoluteZero:
      case CombatMarkerType.payback:
      case CombatMarkerType.creeping:
        return 1 << 30;
      default:
        return 1;
    }
  }

  String get label => const {
        CombatMarkerType.open: 'Open',
        CombatMarkerType.rigged: 'Rigged',
        CombatMarkerType.staggered: 'Staggered',
        CombatMarkerType.thawed: 'Thawed',
        CombatMarkerType.dormantToxin: 'Dormant Toxin',
        CombatMarkerType.lingeringCold: 'Lingering Cold',
        CombatMarkerType.absoluteZero: 'Absolute Zero',
        CombatMarkerType.rimeEternal: 'Rime',
        CombatMarkerType.goaded: 'Goaded',
        CombatMarkerType.relentless: 'Relentless',
        CombatMarkerType.challengerMark: 'Marked',
        CombatMarkerType.deadline: 'Deadline',
        CombatMarkerType.undyingSpent: 'Undying',
        CombatMarkerType.payback: 'Payback',
        CombatMarkerType.rallied: 'Rallied',
        CombatMarkerType.turncoat: 'Turncoat',
        CombatMarkerType.deadfall: 'Deadfall',
        CombatMarkerType.festering: 'Festering',
        CombatMarkerType.sprung: 'Sprung',
        CombatMarkerType.enraged: 'Enraged',
        CombatMarkerType.moveHistory: 'Recent attacks',
        CombatMarkerType.creeping: 'Creeping',
        CombatMarkerType.rearmed: 'Re-armed',
        CombatMarkerType.neurotoxin: 'Neurotoxin',
        CombatMarkerType.deathMark: 'Death Mark',
        CombatMarkerType.plague: 'Plague',
        CombatMarkerType.plagued: 'Plagued',
        CombatMarkerType.blessing: 'Blessed',
        CombatMarkerType.dotCarry: 'Carried damage',
        CombatMarkerType.breaksFired: 'Broken',
        CombatMarkerType.nextMove: 'Next move',
        CombatMarkerType.castHits: 'Hits taken',
        CombatMarkerType.pixieLight: 'Pixie light',
        CombatMarkerType.stuck: 'Stuck',
        CombatMarkerType.cauldron: 'Cauldron',
        CombatMarkerType.cauldronMark: 'Spilled',
        CombatMarkerType.stoneSkin: 'Stone skin',
        CombatMarkerType.rockfall: 'Rockfall',
        CombatMarkerType.temper: 'Temper',
        CombatMarkerType.offBalance: 'Off balance',
        CombatMarkerType.fallen: 'Fallen',
        CombatMarkerType.summons: 'Summoned',
        CombatMarkerType.tide: 'Tide',
        CombatMarkerType.tideMark: 'Tide',
        CombatMarkerType.submerged: 'Submerged',
        CombatMarkerType.regrowth: 'Regrowing',
        CombatMarkerType.resonance: 'Resonance',
        CombatMarkerType.lastHitType: 'Last hit',
        CombatMarkerType.mirrored: 'Reflected',
        CombatMarkerType.mirrorCharge: 'Mirror charge',
        CombatMarkerType.stripping: 'Shield breaker',
        CombatMarkerType.snowstorm: 'Snowstorm',
        CombatMarkerType.veil: 'Snow Veil',
        CombatMarkerType.rimefrost: 'Rimefrost',
        CombatMarkerType.rimeShell: 'Rime Shell',
        CombatMarkerType.returned: 'Returned',
        CombatMarkerType.risen: 'Risen',
        CombatMarkerType.grave: 'Fallen',
        CombatMarkerType.raises: 'Raised',
        CombatMarkerType.deathless: 'Deathless',
        CombatMarkerType.condemned: 'Condemned',
        CombatMarkerType.eclipsed: 'Total Eclipse',
        CombatMarkerType.knelt: 'Knelt',
        CombatMarkerType.abyss: 'Abyssal pull',
        CombatMarkerType.split: 'Split',
        CombatMarkerType.heartbeat: 'Heartbeat',
        CombatMarkerType.adaptTally: 'Adapting',
        CombatMarkerType.adapted: 'Hardened',
      }[this]!;
}

// The Rogue's tricks (vault: Rogue skill tree, Tricks). A Rigged marker
// stores its trick's [code] in its stacks. [damageReduction] is what a
// partial trick takes off the rigged enemy's attack (step 0 of the hit
// order, pooled); 0 for the tricks that turn the attack instead. Appended
// only (codes are saved).
enum RogueTrick {
  // The attack lands at half damage and the enemy takes Physical damage.
  tripwire(1, 'Tripwire', 0.5),
  // The attack hits a random other enemy instead (fizzles if none).
  mirror(2, 'Mirror', 0),
  // The attack lands at 75% and the enemy is Exposed for 8h.
  snare(3, 'Snare', 0.25),
  // The attack hits the attacker itself, at full size and its own type.
  backfire(4, 'Backfire', 0),
  // Smoke Bomb (Tier 4, rigs every enemy): the attack lands at half damage
  // (it can't see the Rogue).
  smokeBomb(5, 'Smoke Bomb', 0.5);

  final int code;
  final String label;
  final double damageReduction;

  const RogueTrick(this.code, this.label, this.damageReduction);

  // A Rigged marker's stacks are code + 100 × extra. The extra is the
  // trick's own number: Double Cross's Tripwire bonus %, or a Mirror or
  // Backfire set off by Spring (its share of the attack, %).
  static const extraStep = 100;
  static const maxCode = 100 * extraStep + 99;

  static RogueTrick? fromStacks(int stacks) =>
      RogueTrick.values.firstWhereOrNull((t) => t.code == stacks % extraStep);

  static int extraOf(int stacks) => stacks ~/ extraStep;

  // Partial tricks spring after the rigged enemy's hit lands; Mirror and
  // Backfire turn the attack before it lands instead.
  bool get sprungOnHit =>
      this == RogueTrick.tripwire ||
      this == RogueTrick.snare ||
      this == RogueTrick.smokeBomb;

  int stacksWith({int extra = 0}) => code + extraStep * extra;
}

// One marker on one holder (an enemy, or the player: the Rogue can rig
// themselves). Keyed by (ownerId, markerType), like a status instance.
class CombatMarker extends Equatable {
  static const tableName = 'CombatMarkers';

  static const ownerIdColumnName = 'ownerId';
  static const markerTypeColumnName = 'markerType';
  static const stacksColumnName = 'stacks';
  // v33 (C11): when the marker was set (Dormant Toxin ripens from it) and
  // another enemy it points at (Turncoat's target). Both optional.
  static const setAtColumnName = 'setAt';
  static const refIdColumnName = 'refId';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName (
      $ownerIdColumnName VARCHAR NOT NULL,
      $markerTypeColumnName INTEGER NOT NULL,
      $stacksColumnName INTEGER NOT NULL DEFAULT 1,
      $setAtColumnName INTEGER,
      $refIdColumnName VARCHAR,
      PRIMARY KEY ($ownerIdColumnName, $markerTypeColumnName)
    );
  ''';

  final String ownerId;
  final CombatMarkerType markerType;
  // How many: Open's stacks at Warrior Tier 5, Dormant Toxin's ripeness.
  final int stacks;
  final DateTime? setAt;
  final String? refId;

  const CombatMarker({
    required this.ownerId,
    required this.markerType,
    this.stacks = 1,
    this.setAt,
    this.refId,
  });

  Map<String, Object?> toMap() => {
        ownerIdColumnName: ownerId,
        markerTypeColumnName: markerType.index,
        stacksColumnName: stacks,
        setAtColumnName: setAt?.millisecondsSinceEpoch,
        refIdColumnName: refId,
      };

  factory CombatMarker.fromMap(Map<String, Object?> map) => CombatMarker(
        ownerId: map[ownerIdColumnName] as String,
        markerType: CombatMarkerType.values[map[markerTypeColumnName] as int],
        stacks: map[stacksColumnName] as int,
        setAt: map[setAtColumnName] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(map[setAtColumnName] as int),
        refId: map[refIdColumnName] as String?,
      );

  CombatMarker copyWith({int? stacks}) => CombatMarker(
      ownerId: ownerId,
      markerType: markerType,
      stacks: stacks ?? this.stacks,
      setAt: setAt,
      refId: refId);

  @override
  List<Object?> get props => [ownerId, markerType, stacks, setAt, refId];
}
