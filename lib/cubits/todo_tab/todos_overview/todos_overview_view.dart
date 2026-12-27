import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/home/nav_cubit.dart';
import 'package:questvale/cubits/home/nav_state.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/combat_status_card.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_cubit.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_item.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_state.dart';
import 'package:questvale/cubits/todo_tab/add_todo/add_todo_page.dart';
import 'package:questvale/cubits/todo_tab/todos_calendar/todos_calendar_cubit.dart';
import 'package:questvale/cubits/todo_tab/todos_calendar/todos_calendar_view.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/tag.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/widgets/qv_damage_toast.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

class TodosOverviewView extends StatelessWidget {
  static const _todoTabIndex = 1;

  const TodosOverviewView({super.key});

  @override
  Widget build(BuildContext context) {
    final todoCubit = context.read<TodosOverviewCubit>();
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Builder(
      builder: (context) => MultiBlocListener(
        listeners: [
          BlocListener<NavCubit, NavState>(
            // The World tab is where combat actually happens, and
            // IndexedStack keeps every tab mounted forever —
            // TodosOverviewCubit's quest/encounter snapshot (feeding
            // CombatStatusCard's enemy row) would otherwise go stale the
            // moment the player leaves and returns.
            listenWhen: (previous, current) =>
                current.tab == _todoTabIndex && previous.tab != _todoTabIndex,
            listener: (context, state) => todoCubit.loadCharacter(),
          ),
          BlocListener<TodosOverviewCubit, TodosOverviewState>(
            listenWhen: (previous, current) =>
                current.lastEnemyDamageTaken != null &&
                current.lastEnemyDamageTaken != previous.lastEnemyDamageTaken,
            listener: (context, state) =>
                showDamageToast(context, state.lastEnemyDamageTaken!),
          ),
        ],
        child: Scaffold(
          floatingActionButton: QvButton(
            width: 60,
            height: 60,
            onTap: () async {
              Character? character = todoCubit.state.character;
              if (character != null) {
                final isCalendarView =
                    todoCubit.state.viewMode == TodosViewMode.calendar;
                await AddTodoPage.showModal(
                  context,
                  () => todoCubit.loadCharacter(),
                  character.id,
                  initialDueDate: isCalendarView
                      ? context.read<TodosCalendarCubit>().state.selectedDate
                      : null,
                );
              }
            },
            child: Center(
              child: QvIcon(
                QvIcons.plus,
                size: 24,
                color: colorScheme.onPrimary,
              ),
            ),
          ),
          // Lower-middle (vault: Tasks & Habits): reachable by either thumb.
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          body: Column(
            children: [
              QvAppBar(
                // Holds the title centred; the default leading pops.
                leading: const SizedBox(width: 60),
                trailingButton: QvAppBarButton(
                  icon: QvIcons.dots,
                  onTap: () => showModalBottomSheet(
                    context: context,
                    backgroundColor: Colors.transparent,
                    builder: (context) => BlocProvider.value(
                      value: todoCubit,
                      child: const TodosOverviewMenuSheet(),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                  ),
                  child: BlocBuilder<TodosOverviewCubit, TodosOverviewState>(
                      builder: (context, todosOverviewState) {
                    if (todosOverviewState.viewMode == TodosViewMode.calendar) {
                      return const TodosCalendarBody();
                    }
                    final visibleTodos = todosOverviewState.visibleTodos;
                    final list = QvFadingScrollable(
                      // One row open at a time; tapping elsewhere closes it.
                      child: SlidableAutoCloseBehavior(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: visibleTodos.length + 1,
                          // The bottom space lets the last row scroll clear
                          // of the centred add button.
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 90),
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return const CombatStatusCard();
                            }
                            final todo = visibleTodos[index - 1];
                            return TodosOverviewItem(
                                key: ValueKey(todo.id), todo: todo);
                          },
                        ),
                      ),
                    );

                    return Column(
                      children: [
                        const _FilterBar(),
                        Expanded(child: list),
                      ],
                    );
                  }),
                ),
              ),
            ],
          ),
          backgroundColor: colorScheme.surface,
        ),
      ),
    );
  }
}

class TodosOverviewMenuSheet extends StatelessWidget {
  const TodosOverviewMenuSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TodosOverviewCubit>();
    return _SheetBackground(
      title: 'List options',
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MenuRow(
                icon: GameIcons.sort,
                label: 'Sort',
                hint: cubit.state.sort == TodoSort.dueDate
                    ? null
                    : cubit.state.sort.name,
                onTap: () => showModalBottomSheet(
                      context: context,
                      backgroundColor: Colors.transparent,
                      builder: (context) => BlocProvider.value(
                        value: cubit,
                        child: const TodosSortSheet(),
                      ),
                    )),
            const _MenuDivider(),
            _MenuRow(
                icon: cubit.state.viewMode == TodosViewMode.calendar
                    ? GameIcons.list
                    : GameIcons.calendarMonth,
                label: cubit.state.viewMode == TodosViewMode.calendar
                    ? 'Swap to List View'
                    : 'Swap to Calendar View',
                onTap: () {
                  cubit.setViewMode(
                    cubit.state.viewMode == TodosViewMode.calendar
                        ? TodosViewMode.list
                        : TodosViewMode.calendar,
                  );
                  Navigator.pop(context);
                }),
          ],
        ),
      ),
    );
  }
}

class TodosFilterSheet extends StatelessWidget {
  /// Which filter to choose for (tag or priority). The quick filters are
  /// chips above the list, so this sheet is just the second step.
  final TodoFilter only;

  const TodosFilterSheet({super.key, required this.only});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TodosOverviewCubit>();
    final state = cubit.state;

    void apply(TodoFilter filter, {Tag? tag, PriorityLevel? priority}) {
      cubit.setFilter(filter, tag: tag, priority: priority);
      Navigator.of(context).popUntil((route) => route.isFirst);
    }

    final byTag = only == TodoFilter.byTag;
    return _SheetBackground(
      title: byTag ? 'Filter by tag' : 'Filter by priority',
      child: SafeArea(
        top: false,
        child: Builder(builder: (context) {
          final colorScheme = Theme.of(context).colorScheme;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (byTag && state.availableTags.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                    'No tags yet. Add one from a task.',
                    style: QvType.body.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.6)),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: byTag
                    ? [
                        for (final tag in state.availableTags)
                          _ChoiceChip(
                            label: tag.name,
                            isSelected: state.filterTag?.characterTagId ==
                                tag.characterTagId,
                            onTap: () => apply(TodoFilter.byTag, tag: tag),
                          ),
                      ]
                    : [
                        for (final p in PriorityLevel.values)
                          _ChoiceChip(
                            label: p.name,
                            isSelected: state.filterPriority == p,
                            onTap: () =>
                                apply(TodoFilter.byPriority, priority: p),
                          ),
                      ],
              ),
              const SizedBox(height: 8),
            ],
          );
        }),
      ),
    );
  }
}

class TodosSortSheet extends StatelessWidget {
  const TodosSortSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<TodosOverviewCubit>();
    final state = cubit.state;
    return _SheetBackground(
      title: 'Sort by',
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in TodoSort.values) ...[
              if (s != TodoSort.values.first) const _MenuDivider(),
              _FilterOptionRow(
                label: s.name,
                isSelected: state.sort == s,
                onTap: () {
                  cubit.setSort(s);
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Backing panel shared by the 3-dot menu sheets. Each sheet is its own
/// route, so it draws its own panel.
class _SheetBackground extends StatelessWidget {
  final String title;
  final Widget child;

  const _SheetBackground({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return QvBackground(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [QvSheetHeader(title: title), child],
      ),
    );
  }
}

/// A recessed well holding one tappable row of a 3-dot menu sheet.
class _RowWell extends StatelessWidget {
  final VoidCallback onTap;
  final Widget child;

  const _RowWell({required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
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
        child: child,
      ),
    );
  }
}

/// The gap between adjacent rows within a 3-dot menu sheet
/// (TodosOverviewMenuSheet, TodosFilterSheet, TodosSortSheet).
class _MenuDivider extends StatelessWidget {
  const _MenuDivider();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(height: 8);
  }
}

class _FilterOptionRow extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _FilterOptionRow({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    return _RowWell(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: QvType.body.copyWith(
                  color:
                      isSelected ? colorScheme.primary : colorScheme.onSurface),
            ),
          ),
          if (isSelected)
            QvIcon(QvIcons.tick, size: 16, color: colorScheme.primary),
        ],
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  /// True when the chip sits directly on the page rather than inside a
  /// card or sheet: an unselected chip is then a small raised card instead
  /// of a recessed well, which would vanish against the page colour.
  final bool onPage;

  const _ChoiceChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.onPage = false,
  });

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return GestureDetector(
      onTap: onTap,
      child: QvPixelBox(
        style: style.withRadius(5),
        colors: isSelected
            ? theme.primaryColors
            : onPage
                ? theme.surfaceContainerColors
                : theme.wellColors,
        kind:
            isSelected || onPage ? QvPixelBoxKind.raised : QvPixelBoxKind.inset,
        compact: true,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Text(
          label,
          style: QvType.small.copyWith(
            color: isSelected ? colorScheme.onPrimary : colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  /// Current non-default value shown at the row's trailing edge (e.g. the
  /// active filter/sort) — null hides it, leaving just the plain label.
  final String? hint;

  final QvIconData icon;

  const _MenuRow(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.hint});

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    return _RowWell(
      onTap: onTap,
      child: Row(
        children: [
          QvIcon(icon, color: colorScheme.primary, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: QvType.body.copyWith(color: colorScheme.onSurface),
            ),
          ),
          if (hint != null)
            Text(
              hint!,
              style: QvType.small.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.5)),
            ),
        ],
      ),
    );
  }
}

/// The list's filters as a row of chips pinned above it, one
/// tap each, instead of a menu that opens a second sheet. Tag and Priority
/// need a further choice, so those two open the filter sheet.
class _FilterBar extends StatelessWidget {
  const _FilterBar();

  static String _label(TodoFilter filter) =>
      filter == TodoFilter.none ? 'To Do' : filter.name;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<TodosOverviewCubit, TodosOverviewState>(
      builder: (context, state) {
        final cubit = context.read<TodosOverviewCubit>();
        void openSheet(TodoFilter only) => showModalBottomSheet(
              context: context,
              backgroundColor: Colors.transparent,
              builder: (context) => BlocProvider.value(
                value: cubit,
                child: TodosFilterSheet(only: only),
              ),
            );
        Widget chip(String label, bool selected, VoidCallback onTap) =>
            // The chip itself is small; the padded detector around it
            // gives a full-height tap target.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Center(
                  child: IgnorePointer(
                    child: _ChoiceChip(
                      label: label,
                      isSelected: selected,
                      onPage: true,
                      onTap: () {},
                    ),
                  ),
                ),
              ),
            );
        return SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            children: [
              for (final f in [
                TodoFilter.today,
                TodoFilter.thisWeek,
                TodoFilter.none,
                TodoFilter.all,
                TodoFilter.completed,
              ])
                chip(_label(f), state.filter == f, () => cubit.setFilter(f)),
              chip(
                state.filter == TodoFilter.byTag && state.filterTag != null
                    ? 'Tag: ${state.filterTag!.name}'
                    : 'Tag',
                state.filter == TodoFilter.byTag,
                () => openSheet(TodoFilter.byTag),
              ),
              chip(
                state.filter == TodoFilter.byPriority &&
                        state.filterPriority != null
                    ? 'Priority: ${state.filterPriority!.name}'
                    : 'Priority',
                state.filter == TodoFilter.byPriority,
                () => openSheet(TodoFilter.byPriority),
              ),
            ],
          ),
        );
      },
    );
  }
}
