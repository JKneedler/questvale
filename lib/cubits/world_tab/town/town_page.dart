import 'package:flutter/material.dart';
import 'package:questvale/cubits/world_tab/town/town_square.dart';

/// Town Square: the permanent root of the World tab's town flow, and — per
/// the Combat & Questing Redesign ticket's second pass — now also where
/// gear/skill management lives. The AP system means this page is only ever
/// visited briefly and with intent, right after a quest: the player has new
/// gear/materials/levels to deal with and wants to fix their loadout and go
/// again, not browse a town menu. So the page leads with the character
/// (stats card), then the town destinations (Quest Board, Shop, etc.) right
/// below it, then gear (skills, equipment) — one scrollable list, styled
/// like the Todo tab's own item rows, replacing both the old button-grid
/// Town Square and the old two-tab Gear Up page.
class TownPage extends StatelessWidget {
  const TownPage({super.key});

  @override
  Widget build(BuildContext context) => const TownSquare();
}
