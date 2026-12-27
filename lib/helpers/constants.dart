import 'package:flutter/material.dart';

const ENCOUNTER_FIRST_PLAY_DELAY = 1000; // 1 second

// The most characters the app holds (vault: Character Select).
const maxCharacters = 5;
// Test characters (developer test kit) sit outside the 5, with their own
// limit (vault: Account Page, "Test characters").
const maxTestCharacters = 3;
const maxCharacterNameLength = 16;

const HEALTH_COLOR = Color(0xffFF4646);
const RAGE_COLOR = Color(0xffFF6231);
// Nameplate markers: Open (the Warrior can spend it) and Staggered.
const openMarkerColor = Color(0xffFFE08A);
const staggeredMarkerColor = Color(0xff9AA3B5);
// Goaded (its next hit is weakened) and Challenger's Mark.
const goadedMarkerColor = Color(0xff8FD18A);
const challengerMarkColor = Color(0xffFF8A65);
// The Rogue's Shadow (vault: Rogue skill tree, Shadow; mint 5CE1A6).
const SHADOW_COLOR = Color(0xff5CE1A6);
const FIRE_MOTE_COLOR = Color(0xffFF6B3D);
const ICE_MOTE_COLOR = Color(0xff3DA9FF);
// A shield's absorb and its segment on a health bar (vault: Combat
// Feedback): a pale steel.
const shieldColor = Color(0xffC9D8E8);
// Heals and lifesteal as floating numbers.
const healColor = Color(0xff6EE07F);
const EXP_COLOR = Color(0xffFFD966);

const GOLD_COLOR = Color(0xffFFD966);
const ACTION_POINTS_COLOR = Colors.white;
const SKILL_POINTS_COLOR = Color(0xffFFD966);

// Todo difficulty/priority tier colors (see DifficultyLevel.color and
// PriorityLevel.color in lib/data/models/todo.dart).
const DIFFICULTY_TRIVIAL_COLOR = Colors.grey;
const DIFFICULTY_EASY_COLOR = Color(0xFFCD7F32); // Bronze
const DIFFICULTY_MEDIUM_COLOR = Color(0xFFC0C0C0); // Silver
const DIFFICULTY_HARD_COLOR = Color(0xFFFFD700); // Gold

const PRIORITY_NONE_COLOR = Colors.grey;
const PRIORITY_LOW_COLOR = Color(0xFF00BFFF); // Light Blue
const PRIORITY_MEDIUM_COLOR = Color(0xFFFFA500); // Orange
const PRIORITY_HIGH_COLOR = Color(0xFFDC143C); // Red

// Combat
// No flat BASE_HEALTH here — max HP's base and per-level terms are per-class
// (CharacterClass.baseMaxHealth / healthPerLevel), read by
// PlayerCombatStats.maxHealth.
const BASE_CRIT_CHANCE = .05;
const BASE_CRIT_DAMAGE_MULTIPLIER = 1.5;

// Mage's Mote resource: one cap shared by both elements (vault: Mage skill
// tree). This is the Tier 1 cap; it grows by tier (MageMotes.capForLevel),
// and a mote generated past the cap fizzles.
const MOTE_CAP_BASE = 3;

// AppTheme, APP_THEMES, DEFAULT_THEME_ID, GRAY_FILTER_MATRIX and
// SCROLL_FADE_DISTANCE all moved to jk_pixel_ui's
// own lib/src/constants.dart as part of the UI-kit extraction — they're
// generic theming/geometry, not game data. Import
// package:jk_pixel_ui/jk_pixel_ui.dart wherever this file's code used to
// reach for one of those.
