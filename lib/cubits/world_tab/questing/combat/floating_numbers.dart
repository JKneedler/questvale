import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Floating numbers (vault: Combat Feedback, "Floating Numbers"): live
// combat events rise and fade over the enemy or player they happened to.
// Only events from the last few seconds play; anything older resolved
// while away and belongs to the recap.

// How recent an event must be to play as a number.
const liveEventWindow = Duration(seconds: 30);

// Where a number rises: over this enemy, or over the player.
const playerAnchor = 'player';

enum FloatingSize { small, body, title }

class FloatingNumber {
  // An enemy id, or [playerAnchor].
  final String anchor;
  final String text;
  final Color color;
  final FloatingSize size;
  // A smaller second part beside it, e.g. a shield's "(12)".
  final String? extra;
  final Color? extraColor;

  const FloatingNumber({
    required this.anchor,
    required this.text,
    required this.color,
    this.size = FloatingSize.body,
    this.extra,
    this.extraColor,
  });

  @override
  String toString() => 'FloatingNumber($anchor "$text" ${size.name}'
      '${extra == null ? '' : ' + "$extra"'})';
}

String _signed(int n) => n > 0 ? '+$n' : '−${-n}';

String _resourceName(CombatResource resource) {
  switch (resource) {
    case CombatResource.rage:
      return 'Rage';
    case CombatResource.shadow:
      return 'Shadow';
    case CombatResource.fireMote:
      return 'Fire mote';
    case CombatResource.iceMote:
      return 'Ice mote';
  }
}

Color _resourceColor(CombatResource resource) {
  switch (resource) {
    case CombatResource.rage:
      return RAGE_COLOR;
    case CombatResource.shadow:
      return SHADOW_COLOR;
    case CombatResource.fireMote:
      return FIRE_MOTE_COLOR;
    case CombatResource.iceMote:
      return ICE_MOTE_COLOR;
  }
}

// The number [event] shows, or null when it shows none. [characterId] is
// the player's id (events on the player rise over the player). Pure.
FloatingNumber? floatingNumberFor(CombatEvent event, String characterId) {
  String anchorOf(String? id) =>
      id == null || id == characterId ? playerAnchor : id;
  switch (event.kind) {
    case CombatEventKind.damage:
      final anchor = anchorOf(event.targetId);
      final type = event.damageType == null
          ? null
          : DamageType.values[event.damageType!];
      final color = type?.color ?? Colors.white;
      final absorbed = event.absorbed > 0 ? '(${event.absorbed})' : null;
      if (event.blocked) {
        return FloatingNumber(
            anchor: anchor,
            text: 'Blocked',
            color: Colors.white,
            size: FloatingSize.small);
      }
      if (event.executed) {
        return FloatingNumber(
            anchor: anchor,
            text: 'Execute',
            color: Colors.white,
            size: FloatingSize.title);
      }
      if (event.amount <= 0) {
        // Wholly soaked by a shield: just the absorb.
        return absorbed == null
            ? null
            : FloatingNumber(
                anchor: anchor,
                text: absorbed,
                color: shieldColor,
                size: FloatingSize.small);
      }
      final tick = event.cause == CombatEventCause.tick;
      return FloatingNumber(
        anchor: anchor,
        text: event.isCrit ? '${event.amount}!' : '${event.amount}',
        color: color,
        size: event.isCrit || event.killed
            ? FloatingSize.title
            : tick
                ? FloatingSize.small
                : FloatingSize.body,
        extra: absorbed,
        extraColor: shieldColor,
      );
    case CombatEventKind.heal:
      if (event.amount <= 0) return null;
      return FloatingNumber(
          anchor: anchorOf(event.targetId),
          text: '+${event.amount}',
          color: healColor);
    case CombatEventKind.miss:
      return FloatingNumber(
          anchor: anchorOf(event.targetId),
          text: 'Miss',
          color: Colors.white,
          size: FloatingSize.small);
    case CombatEventKind.resource:
      // Gains only: a spend is the player's own cast.
      if (event.amount <= 0 || event.detail == null) return null;
      final resource = CombatResource.values[event.detail!];
      return FloatingNumber(
          anchor: playerAnchor,
          text: '${_signed(event.amount)} ${_resourceName(resource)}',
          color: _resourceColor(resource),
          size: FloatingSize.small);
    default:
      return null;
  }
}

// Whether [event] is recent enough to play as a number. Pure.
bool isLiveEvent(CombatEvent event, DateTime now) =>
    now.difference(event.at) <= liveEventWindow;

/// The layer of numbers over the battlefield. [anchorFor] finds where an
/// anchor stands in this layer's coordinates (null when it isn't on
/// screen); [play] adds numbers.
class FloatingNumbersLayer extends StatefulWidget {
  final Offset? Function(String anchor) anchorFor;

  const FloatingNumbersLayer({super.key, required this.anchorFor});

  @override
  State<FloatingNumbersLayer> createState() => FloatingNumbersLayerState();
}

class _Live {
  final int id;
  final FloatingNumber number;
  final Offset at;
  final Duration delay;
  const _Live(this.id, this.number, this.at, this.delay);
}

class FloatingNumbersLayerState extends State<FloatingNumbersLayer> {
  final List<_Live> _live = [];
  int _nextId = 0;

  // Time between numbers on one target, and the sideways step between them.
  static const _stagger = Duration(milliseconds: 180);
  static const _step = 10.0;

  void play(List<FloatingNumber> numbers) {
    final perAnchor = <String, int>{};
    final added = <_Live>[];
    for (final number in numbers) {
      final at = widget.anchorFor(number.anchor);
      if (at == null) continue;
      final i = perAnchor[number.anchor] ?? 0;
      perAnchor[number.anchor] = i + 1;
      // Alternate left and right of the target, a little further each time.
      final side = i == 0 ? 0.0 : (i.isOdd ? 1 : -1) * _step * ((i + 1) ~/ 2);
      added.add(_Live(
          _nextId++, number, at.translate(side, -4.0 * (i % 3)), _stagger * i));
    }
    if (added.isEmpty) return;
    setState(() => _live.addAll(added));
  }

  void _done(int id) {
    if (!mounted) return;
    setState(() => _live.removeWhere((l) => l.id == id));
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final live in _live)
            Positioned(
              left: live.at.dx,
              top: live.at.dy,
              child: FractionalTranslation(
                translation: const Offset(-0.5, -1),
                child: _Rising(
                  key: ValueKey(live.id),
                  number: live.number,
                  delay: live.delay,
                  onDone: () => _done(live.id),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Rising extends StatefulWidget {
  final FloatingNumber number;
  final Duration delay;
  final VoidCallback onDone;

  const _Rising(
      {super.key,
      required this.number,
      required this.delay,
      required this.onDone});

  @override
  State<_Rising> createState() => _RisingState();
}

class _RisingState extends State<_Rising> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200));
  Timer? _start;

  @override
  void initState() {
    super.initState();
    _start = Timer(widget.delay, () {
      if (mounted) _controller.forward().whenComplete(widget.onDone);
    });
  }

  @override
  void dispose() {
    _start?.cancel();
    _controller.dispose();
    super.dispose();
  }

  TextStyle _style(FloatingSize size) {
    switch (size) {
      case FloatingSize.small:
        return QvType.small;
      case FloatingSize.body:
        return QvType.body;
      case FloatingSize.title:
        return QvType.title;
    }
  }

  // Text with a hard 1px black drop, so it reads on any scene.
  Widget _dropped(String text, TextStyle style, Color color) => Stack(
        children: [
          Transform.translate(
            offset: const Offset(1, 1),
            child: Text(text,
                style: style.copyWith(color: Colors.black, height: 1)),
          ),
          Text(text, style: style.copyWith(color: color, height: 1)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final number = widget.number;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        if (t <= 0 || t >= 1) return const SizedBox.shrink();
        final opacity = t < 0.1 ? t / 0.1 : (t > 0.7 ? (1 - t) / 0.3 : 1.0);
        return Transform.translate(
          offset: Offset(0, -26 * t),
          child: Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _dropped(number.text, _style(number.size), number.color),
          if (number.extra != null) ...[
            const SizedBox(width: 3),
            _dropped(
                number.extra!, QvType.small, number.extraColor ?? Colors.white),
          ],
        ],
      ),
    );
  }
}
