import 'package:flutter/material.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:questvale/cubits/character_select/active_character_cubit.dart';
import 'package:questvale/cubits/character_select/new_character_page.dart';
import 'package:questvale/cubits/achievements/achievement_cubit.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/cubits/settings/account/account_sheets.dart';
import 'package:questvale/cubits/settings/developer_mode_cubit.dart';
import 'package:questvale/cubits/settings/dev/time_skip_sheet.dart';
import 'package:questvale/cubits/settings/dev/character_setup_sheets.dart';
import 'package:questvale/cubits/settings/dev/dev_widgets.dart';
import 'package:questvale/cubits/settings/dev/preset_sheet.dart';
import 'package:questvale/cubits/settings/dev/gear_builder_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:questvale/cubits/todo_tab/todo_form/todo_form_sheet.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/cubits/home/nav_cubit.dart';
import 'package:questvale/cubits/home/nav_state.dart';
import 'package:questvale/cubits/settings/settings_cubit.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:sqflite/sqflite.dart';

/// The third tab: an account page laid out like a
/// phone's settings app — grouped sections of rows. See the vault's
/// "Account Page" note.
class AccountView extends StatelessWidget {
  final Character character;

  const AccountView({super.key, required this.character});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SettingsCubit>();
    final activeTheme = context.watch<ThemeCubit>().state.theme;
    final developerMode = context.watch<DeveloperModeCubit>().state;
    final activeState = context.watch<ActiveCharacterCubit>().state;
    final isTest = activeState.activeIsTest;
    final freeCasting = context.watch<PlayerCubit>().state.freeCasting;
    final noCooldowns = context.watch<PlayerCubit>().state.noCooldowns;

    void confirm({
      required String title,
      required String description,
      required String confirmLabel,
      required Future<void> Function() onConfirm,
    }) =>
        QvConfirmationModal.showModal(
          context,
          title: title,
          description: description,
          confirmLabel: confirmLabel,
          destructive: true,
          onConfirm: onConfirm,
        );

    // Runs a developer action, then says what it did. The message is built
    // from the character before and after, so an action that had nothing
    // to do (no skill points, nothing to unlock) says so instead of
    // claiming success.
    VoidCallback run(
      Future<void> Function() action,
      String Function(Character before, Character after) message,
    ) =>
        () async {
          final before = cubit.state.character;
          await action();
          if (!context.mounted) return;
          showMessageToast(context, message(before, cubit.state.character));
        };

    return BlocListener<AccountCubit, AccountState>(
      listenWhen: (a, b) => b.message != null && a.message != b.message,
      listener: (context, state) {
        showMessageToast(context, state.message!);
        context.read<AccountCubit>().clearMessage();
      },
      child: Column(
        children: [
          const QvAppBar(title: 'Account'),
          Expanded(
            child: QvFadingScrollable(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
                children: [
                  _Section(
                    label: 'Account',
                    children: [
                      _AccountRow(characterId: character.id, isTest: isTest)
                    ],
                  ),
                  _Section(
                    label: 'Character',
                    children: [
                      _Row(
                        label: 'Name',
                        chip: isTest ? 'Test' : null,
                        value: character.name,
                        chevron: true,
                        onTap: () => _showSheet(
                          context,
                          BlocProvider.value(
                            value: cubit,
                            child: _RenameSheet(initialName: character.name),
                          ),
                          scrollControlled: true,
                        ),
                      ),
                      _Row(
                        label: 'Switch character',
                        value: character.name,
                        chevron: true,
                        onTap: () =>
                            context.read<ActiveCharacterCubit>().showSelect(),
                      ),
                      _Row(
                        label: 'Delete character',
                        destructive: true,
                        onTap: () {
                          final activeCubit =
                              context.read<ActiveCharacterCubit>();
                          confirm(
                            title: 'Delete ${character.name}?',
                            description:
                                'Its to-dos, habits, gear and progress are gone '
                                'for good. This can\'t be undone.',
                            confirmLabel: 'Delete',
                            onConfirm: () async {
                              final accountCubit = context.read<AccountCubit>();
                              await activeCubit.deleteCharacter(character.id);
                              // Out of the account too, or the next sign-in would bring
                              // it back.
                              if (!isTest) {
                                await accountCubit
                                    .characterDeleted(character.id);
                              }
                            },
                          );
                        },
                      ),
                    ],
                  ),
                  _Section(
                    label: 'Appearance',
                    children: [
                      _Row(
                        label: 'Theme',
                        value: activeTheme.displayName,
                        swatch: activeTheme.primaryMain,
                        chevron: true,
                        onTap: () => _showSheet(
                          context,
                          BlocProvider.value(
                            value: cubit,
                            child: const _ThemeSheet(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  _Section(
                    label: 'Statistics',
                    children: [_StatsRows(character: character)],
                  ),
                  // Developer mode (vault: Account Page, "Developer Test
                  // Kit"). On a real character only the way to a test
                  // character shows; the tools change test characters only.
                  if (developerMode && isTest) ...[
                    _Section(
                      label: 'Dev · Test character',
                      children: [
                        _Row(
                          label: 'Apply preset',
                          chevron: true,
                          onTap: () => showDevSheet(
                              context,
                              BlocProvider.value(
                                  value: cubit, child: const PresetSheet())),
                        ),
                      ],
                    ),
                    _Section(
                      label: 'Dev · Character',
                      children: [
                        _Row(
                          label: 'Set level',
                          value: 'LVL ${character.level}',
                          chevron: true,
                          onTap: () => showDevSheet(
                              context,
                              BlocProvider.value(
                                  value: cubit, child: const SetLevelSheet())),
                        ),
                        _Row(
                          label: 'Skills',
                          value: '${character.skills.length} owned',
                          chevron: true,
                          onTap: () => showDevSheet(
                              context,
                              BlocProvider.value(
                                  value: cubit, child: const SkillsSheet())),
                        ),
                        _Row(
                          label: 'Refill AP, health and flask',
                          value: '${character.actionPoints} AP',
                          onTap: run(
                              cubit.refill,
                              (_, after) =>
                                  'Now ${after.actionPoints} AP, full health and a full flask'),
                        ),
                        _Row(
                          label: 'Health Flask tier',
                          chevron: true,
                          onTap: () async {
                            final tier = await cubit.cycleFlaskTier();
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                tier == null
                                    ? 'Test characters only'
                                    : 'Flask now Tier ${HealthFlask.ofTier(tier).tierNumeral}');
                          },
                        ),
                        _Row(
                          label: 'Free casting',
                          value: freeCasting ? 'On' : 'Off',
                          onTap: () async {
                            await cubit.setFreeCasting(!freeCasting);
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                freeCasting
                                    ? 'Skills cost AP again'
                                    : 'Skills cost no AP');
                          },
                        ),
                        _Row(
                          label: 'No cooldowns',
                          value: noCooldowns ? 'On' : 'Off',
                          onTap: () async {
                            await cubit.setNoCooldowns(!noCooldowns);
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                noCooldowns
                                    ? 'Skills have cooldowns again'
                                    : 'Skills have no cooldowns');
                          },
                        ),
                        _Row(
                          label: 'Add 500 gold',
                          value: '${character.gold} gold',
                          onTap: run(() => cubit.addGold(500),
                              (_, after) => 'Now ${after.gold} gold'),
                        ),
                        _Row(
                          label: 'Add 50 of every shard',
                          onTap: () async {
                            final kinds = await cubit.addUpgradeMaterials(50);
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                kinds == null || kinds == 0
                                    ? 'No upgrade materials'
                                    : 'Added 50 of each of $kinds shards');
                          },
                        ),
                        _Row(
                          label: 'Add 100 of every herb and part',
                          onTap: () async {
                            final kinds = await cubit.addIngredients(100);
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                kinds == null
                                    ? 'Test characters only'
                                    : 'Added 100 of each of $kinds ingredients');
                          },
                        ),
                        _Row(
                          label: 'Brew every potion to Lv5',
                          onTap: () async {
                            final ok = await cubit.maxAllPotions();
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                ok
                                    ? 'Every potion is Lv5'
                                    : 'Test characters only');
                          },
                        ),
                        _Row(
                          label: 'Add 10 random runes',
                          onTap: () async {
                            final added = await cubit.addRandomRunes(10);
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                added == null
                                    ? 'Test characters only'
                                    : 'Added 10 runes');
                          },
                        ),
                        _Row(
                          label: 'Add 100 Rune Dust',
                          onTap: () async {
                            final added = await cubit.addRuneDust(100);
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                added
                                    ? 'Added 100 Rune Dust'
                                    : 'Test characters only');
                          },
                        ),
                        _Row(
                          label: 'Add 50 Mastery AP to every skill',
                          onTap: run(
                            cubit.addMasteryApToAllSkills,
                            (before, after) => after.skills.isEmpty
                                ? 'No skills owned'
                                : 'Mastery AP added',
                          ),
                        ),
                      ],
                    ),
                    _Section(
                      label: 'Dev · Achievements',
                      children: [
                        _Row(
                          label: 'Add 3 Mastery Tokens',
                          onTap: () async {
                            final ok = await cubit.grantMasteryTokens(3);
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                ok
                                    ? 'Added 3 Mastery Tokens'
                                    : 'Test characters only');
                          },
                        ),
                        _Row(
                          label: 'Earn every achievement',
                          onTap: () async {
                            final earned = await cubit.earnEveryAchievement();
                            if (!context.mounted || earned == null) return;
                            if (earned == 0) {
                              showMessageToast(context, 'All already earned');
                            }
                          },
                        ),
                        _Row(
                          label: 'Reset achievements',
                          destructive: true,
                          onTap: () => confirm(
                            title: 'Reset achievements?',
                            description: 'Clears every achievement and the '
                                'banked Mastery Tokens. Tokens already on '
                                'skills stay. What your save proves is '
                                'earned again on the next reload, as one '
                                '"While you were away" summary.',
                            confirmLabel: 'Reset',
                            onConfirm: cubit.resetAchievements,
                          ),
                        ),
                      ],
                    ),
                    _Section(
                      label: 'Dev · Gear',
                      children: [
                        _Row(
                          label: 'Gear builder',
                          chevron: true,
                          onTap: () => showDevSheet(
                              context,
                              BlocProvider.value(
                                  value: cubit,
                                  child: const GearBuilderSheet())),
                        ),
                        _Row(
                          label: 'Generate 10 loot',
                          onTap: run(cubit.generateLoot,
                              (_, __) => 'Added 10 items to your inventory'),
                        ),
                        _Row(
                          label: 'Delete all equipment',
                          destructive: true,
                          onTap: () => confirm(
                            title: 'Delete all equipment?',
                            description: 'Unequips and deletes every piece of '
                                'gear you own, worn or not. This can\'t be '
                                'undone.',
                            confirmLabel: 'Delete',
                            onConfirm: cubit.deleteAllEquipment,
                          ),
                        ),
                      ],
                    ),
                    _Section(
                      label: 'Dev · Quest',
                      children: [
                        _TimeSkipRow(characterId: character.id),
                        _Row(
                          label: 'Reset dummies',
                          onTap: () async {
                            final reset = await cubit.resetDummies();
                            if (!context.mounted) return;
                            showMessageToast(
                                context,
                                reset == 0
                                    ? 'No Training Grounds fight in progress'
                                    : 'Reset $reset ${reset == 1 ? 'dummy' : 'dummies'}');
                          },
                        ),
                        _Row(
                          label: 'Defeat all enemies in this fight',
                          onTap: () async {
                            final defeated = await cubit.defeatAllEnemies();
                            if (!context.mounted) return;
                            showMessageToast(
                              context,
                              defeated == 0
                                  ? 'No fight in progress'
                                  : 'Defeated $defeated '
                                      '${defeated == 1 ? 'enemy' : 'enemies'}',
                            );
                          },
                        ),
                        _Row(
                          label: 'Reset all skill cooldowns',
                          destructive: true,
                          onTap: () => confirm(
                            title: 'Reset skill cooldowns?',
                            description: 'Clears every skill\'s cooldown so '
                                'they\'re all ready to cast again immediately. '
                                'This can\'t be undone.',
                            confirmLabel: 'Reset',
                            onConfirm: cubit.resetAllSkillCooldowns,
                          ),
                        ),
                        _Row(
                          label: 'Cancel the current quest',
                          destructive: true,
                          onTap: () => confirm(
                            title: 'Cancel the current quest?',
                            description:
                                'Ends your active quest and deletes any '
                                'progress in it. This can\'t be undone.',
                            confirmLabel: 'Cancel Quest',
                            onConfirm: cubit.cancelQuest,
                          ),
                        ),
                      ],
                    ),
                    _Section(
                      label: 'Dev · Danger',
                      children: [
                        _Row(
                          label: 'Delete all tasks and habits',
                          destructive: true,
                          onTap: () => confirm(
                            title: 'Delete all tasks?',
                            description: 'Deletes every task and habit, along '
                                'with their reminders and tag assignments. Your '
                                'tags themselves are kept. This can\'t be undone.',
                            confirmLabel: 'Delete',
                            onConfirm: cubit.deleteAllTodos,
                          ),
                        ),
                        _Row(
                          label: 'Delete all tags',
                          destructive: true,
                          onTap: () => confirm(
                            title: 'Delete all tags?',
                            description:
                                'Removes every tag you\'ve created and '
                                'untags all tasks. This can\'t be undone.',
                            confirmLabel: 'Delete',
                            onConfirm: cubit.deleteAllTags,
                          ),
                        ),
                        _Row(
                          label: 'Reset character',
                          destructive: true,
                          onTap: () => confirm(
                            title: 'Reset character?',
                            description:
                                'Resets level progress, gold, exp, AP, '
                                'equipment, and skills back to a fresh start. '
                                'Your tasks and name are kept. This can\'t be '
                                'undone.',
                            confirmLabel: 'Reset',
                            onConfirm: cubit.resetCharacter,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (developerMode)
                    _Section(
                      label: 'Developer',
                      children: [
                        _Row(
                          label: 'New test character',
                          value:
                              '${activeState.testCount} / $maxTestCharacters',
                          chevron: true,
                          onTap: () {
                            if (activeState.atTestCap) {
                              showMessageToast(
                                  context,
                                  '$maxTestCharacters test characters is the '
                                  'most you can have');
                              return;
                            }
                            Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute(
                                builder: (_) => BlocProvider.value(
                                  value: context.read<ActiveCharacterCubit>(),
                                  child: const NewCharacterPage(isTest: true),
                                ),
                              ),
                            );
                          },
                        ),
                        if (!isTest)
                          _Row(
                            label: 'Switch to a test character',
                            chevron: true,
                            onTap: () => context
                                .read<ActiveCharacterCubit>()
                                .showSelect(),
                          ),
                        _Row(
                          label: 'Turn off developer mode',
                          onTap: () =>
                              context.read<DeveloperModeCubit>().turnOff(),
                        ),
                      ],
                    ),
                  const _Section(
                    label: 'About',
                    children: [_VersionRow()],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showSheet(BuildContext context, Widget child,
        {bool scrollControlled = false}) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useRootNavigator: true,
      isScrollControlled: scrollControlled,
      builder: (_) => child,
    );

/// A muted label above one raised card whose rows are split by thin lines.
class _Section extends StatelessWidget {
  final String label;
  final List<Widget> children;

  const _Section({required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final depth = (style.lip + style.shadow) * style.px;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: Text(
            label,
            style: QvType.body
                .copyWith(color: colorScheme.onSurface.withValues(alpha: 0.6)),
          ),
        ),
        QvPixelBox(
          style: style,
          colors: theme.surfaceContainerColors,
          padding: EdgeInsets.fromLTRB(0, 4, 0, 4 + depth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const _RowDivider(),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 14),
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
      );
}

/// One settings row: label on the left; value, colour swatch and chevron
/// on the right. Dims while pressed, since most rows act immediately.
class _Row extends StatefulWidget {
  final String label;
  final String? value;
  final Color? swatch;
  // A small chip before the value (e.g. "Test" on a test character).
  final String? chip;
  final bool chevron;
  final bool destructive;
  final VoidCallback? onTap;

  const _Row({
    required this.label,
    this.value,
    this.swatch,
    this.chip,
    this.chevron = false,
    this.destructive = false,
    this.onTap,
  });

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown:
          widget.onTap == null ? null : (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: Opacity(
        opacity: _pressed ? 0.5 : 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    style: QvType.body.copyWith(
                      color: widget.destructive
                          ? colorScheme.error
                          : colorScheme.onSurface,
                    ),
                  ),
                ),
                if (widget.chip != null) ...[
                  QvInfoChip(label: widget.chip!),
                  const SizedBox(width: 8),
                ],
                if (widget.swatch != null) ...[
                  Container(width: 10, height: 10, color: widget.swatch),
                  const SizedBox(width: 8),
                ],
                if (widget.value != null)
                  Text(widget.value!,
                      style: QvType.body.copyWith(color: muted)),
                if (widget.chevron) ...[
                  const SizedBox(width: 8),
                  QvIcon(QvIcons.chevronRight, color: muted, size: 12),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Developer → Time skip, showing how far ahead the test character's
/// clock is. Rebuilds on every skip, since the clock isn't in any state.
class _TimeSkipRow extends StatelessWidget {
  final String characterId;

  const _TimeSkipRow({required this.characterId});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: Clock.skips,
      builder: (context, _) => _Row(
        label: 'Time skip',
        value: Clock.offset == Duration.zero
            ? null
            : '+${DataFormatters.formatSpan(Clock.offset)}',
        chevron: true,
        onTap: () => showTimeSkipSheet(context, characterId),
      ),
    );
  }
}

/// About → Version, read from the build. Tapping it
/// [DeveloperModeCubit.tapsToEnable] times turns developer mode on (vault:
/// Account Page, "Developer mode").
class _VersionRow extends StatefulWidget {
  const _VersionRow();

  @override
  State<_VersionRow> createState() => _VersionRowState();
}

class _VersionRowState extends State<_VersionRow> {
  String? _version;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) {
        setState(() => _version = '${info.version} (${info.buildNumber})');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return _Row(
      label: 'Version',
      value: _version ?? '',
      onTap: () async {
        final turnedOn = await context.read<DeveloperModeCubit>().tapVersion();
        if (turnedOn && context.mounted) {
          showMessageToast(context, 'Developer mode on');
        }
      },
    );
  }
}

/// The Account section's one row (vault: Account Page; Cloud Sync). Signed
/// out it says the data is on this device only and, when this build has
/// Firebase, opens the sign-in sheet. Signed in it shows the account.
class _AccountRow extends StatelessWidget {
  final String characterId;
  final bool isTest;

  const _AccountRow({required this.characterId, required this.isTest});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final account = context.watch<AccountCubit>().state;
    final busy = account.status != AccountStatus.idle;
    final signedIn = account.account;
    final canSignIn = account.available && signedIn == null && !busy;
    final canOpen = signedIn != null &&
        account.status != AccountStatus.signingIn &&
        account.status != AccountStatus.signingOut;

    final String title;
    final String subtitle;
    if (signedIn != null) {
      title = signedIn.displayName ?? signedIn.email ?? 'Signed in';
      subtitle =
          _backupLabel(account, characterId: characterId, isTest: isTest);
    } else {
      title = busy ? 'Signing in\u2026' : 'Not signed in';
      subtitle = 'Your data is stored on this device only';
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canSignIn
          ? () => showSignInSheet(context)
          : canOpen
              ? () => showAccountSheet(context)
              : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          children: [
            QvPixelBox(
              style: style.withRadius(5),
              colors: theme.wellColors,
              kind: QvPixelBoxKind.inset,
              padding: const EdgeInsets.all(8),
              child: QvIcon(GameIcons.navPerson, size: 32, color: muted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          QvType.body.copyWith(color: colorScheme.onSurface)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: QvType.small.copyWith(color: muted)),
                ],
              ),
            ),
            if (busy)
              const QvLoadingIndicator()
            else if (canSignIn || canOpen) ...[
              const SizedBox(width: 8),
              QvIcon(QvIcons.chevronRight, color: muted, size: 12),
            ],
          ],
        ),
      ),
    );
  }
}

/// The signed-in row's second line: this character's backup state.
String _backupLabel(AccountState account,
    {required String characterId, required bool isTest}) {
  if (isTest) return 'Test characters stay on this device';
  switch (account.status) {
    case AccountStatus.signingIn:
    case AccountStatus.backingUp:
      return 'Backing up\u2026';
    case AccountStatus.signingOut:
      return 'Signing out\u2026';
    case AccountStatus.deletingAccount:
      return 'Deleting account\u2026';
    case AccountStatus.idle:
    case AccountStatus.takingOver:
      break;
  }
  final at = account.backedUpAt[characterId];
  final label = at == null ? 'Not backed up yet' : backedUpLabel(at);
  return account.lastBackupFailed
      ? '$label \u00b7 waiting for a connection'
      : label;
}

/// The statistics rows. Reloads whenever the character changes or the tab
/// is shown again, since tasks are completed on another tab.
class _StatsRows extends StatefulWidget {
  final Character character;

  const _StatsRows({required this.character});

  @override
  State<_StatsRows> createState() => _StatsRowsState();
}

class _StatsRowsState extends State<_StatsRows> {
  CharacterStats? _stats;
  int? _badges;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_StatsRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.character != widget.character) _load();
  }

  Future<void> _load() async {
    final achievements = context.read<AchievementCubit?>();
    final stats = await CharacterRepository(db: context.read<Database>())
        .getCharacterStats(widget.character.id);
    final badges = achievements == null
        ? null
        : await achievements.service.badgeCount(widget.character.id);
    if (mounted) {
      setState(() {
        _stats = stats;
        _badges = badges;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    return BlocListener<NavCubit, NavState>(
      listenWhen: (a, b) => a.tab != b.tab,
      listener: (_, __) => _load(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Row(
            label: 'Tasks completed',
            value: stats == null ? '-' : '${stats.totalCompleted}',
          ),
          const _RowDivider(),
          _Row(
            label: 'Longest streak',
            value: stats == null ? '-' : '${stats.longestStreakAchieved}',
          ),
          const _RowDivider(),
          _Row(
            label: 'Badges earned',
            value: _badges == null ? '-' : '${_badges!}',
          ),
        ],
      ),
    );
  }
}

class _SheetShell extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SheetShell({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return QvBackground(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            QvSheetHeader(title: title),
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One selectable option in a sheet: a recessed well, ticked when chosen.
class _OptionWell extends StatelessWidget {
  final String label;
  final bool selected;
  final List<Color> swatches;
  final VoidCallback onTap;

  const _OptionWell({
    required this.label,
    required this.selected,
    required this.onTap,
    this.swatches = const [],
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: QvPixelBox(
        style: style.withRadius(5),
        colors: theme.wellColors,
        kind: QvPixelBoxKind.inset,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            for (final c in swatches)
              Container(width: 12, height: 18, color: c),
            if (swatches.isNotEmpty) const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: QvType.body.copyWith(
                    color:
                        selected ? colorScheme.primary : colorScheme.onSurface),
              ),
            ),
            if (selected)
              QvIcon(QvIcons.tick, size: 16, color: colorScheme.primary),
          ],
        ),
      ),
    );
  }
}

class _ThemeSheet extends StatelessWidget {
  const _ThemeSheet();

  @override
  Widget build(BuildContext context) {
    final active = context.watch<ThemeCubit>().state.theme;
    return _SheetShell(
      title: 'Theme',
      children: [
        for (final theme in APP_THEMES.values)
          _OptionWell(
            label: theme.displayName,
            selected: theme.id == active.id,
            swatches: [
              theme.primaryMain,
              theme.surfaceContainerMain,
              theme.surfaceMain,
            ],
            onTap: () {
              context.read<SettingsCubit>().setTheme(theme.id);
              Navigator.pop(context);
            },
          ),
      ],
    );
  }
}

/// Account → Name: renames the active character. Form header: X on the
/// left, the title in the centre, Save on the right (vault: Bubble Style,
/// "Sheet header").
class _RenameSheet extends StatefulWidget {
  final String initialName;

  const _RenameSheet({required this.initialName});

  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);
  late String _name = widget.initialName;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final trimmed = _name.trim();
    final tooLong = trimmed.length > maxCharacterNameLength;
    final canSave =
        trimmed.isNotEmpty && !tooLong && trimmed != widget.initialName;
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: QvBackground(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TodoFormHeader(
                title: 'Name',
                onCancel: () => Navigator.of(context).pop(),
                onConfirm: canSave
                    ? () async {
                        final navigator = Navigator.of(context);
                        await context
                            .read<SettingsCubit>()
                            .renameCharacter(trimmed);
                        navigator.pop();
                      }
                    : null,
              ),
              QvPixelBox(
                style: QvPixelStyle.standard.withRadius(5),
                colors: theme.wellColors,
                kind: QvPixelBoxKind.inset,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: QvTextField(
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onChanged: (value) => setState(() => _name = value),
                ),
              ),
              if (tooLong)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Text(
                    'Names are up to $maxCharacterNameLength characters',
                    style: QvType.small.copyWith(color: colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
