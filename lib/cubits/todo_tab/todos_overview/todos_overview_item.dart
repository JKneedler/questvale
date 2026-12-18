import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_cubit.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/cubits/todo_tab/edit_todo/edit_todo_page.dart';
import 'package:questvale/widgets/qv_ap_toast.dart';
import '../../../data/models/todo.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

class TodosOverviewItem extends StatefulWidget {
  final Todo todo;
  const TodosOverviewItem({super.key, required this.todo});

  @override
  State<TodosOverviewItem> createState() => _TodosOverviewItemState();
}

class _TodosOverviewItemState extends State<TodosOverviewItem> {
  bool isHighlighted = false;
  bool _fadingOut = false;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final todoCubit = context.read<TodosOverviewCubit>();
    final isPastDue = widget.todo.dueDate != null &&
        widget.todo.dueDate!.isBefore(DateTime.now());
    // Soft Bubble style: metadata reads as pill chips rather than bare
    // icons and text.
    final bubble = QvPixelStyleScope.of(context)?.bubbleLayout ?? false;
    final dimmed = colorScheme.onSurface.withValues(alpha: 0.5);
    final chips = <Widget>[
      if (widget.todo.isHabit)
        _MetaChip(
          icon: Symbols.local_fire_department_rounded,
          label: '${widget.todo.currentStreak}',
          color: colorScheme.primary,
        ),
      if (widget.todo.difficulty != DifficultyLevel.trivial)
        _MetaChip(
          icon: Symbols.trophy_rounded,
          label: widget.todo.difficulty.name,
          color: widget.todo.difficulty.color,
          labelColor: dimmed,
        ),
      if (widget.todo.dueDate != null)
        _MetaChip(
          icon: Symbols.event_rounded,
          label: DataFormatters.formatDateTime(
              widget.todo.dueDate!, widget.todo.hasTime),
          color: isPastDue ? colorScheme.error : dimmed,
        ),
    ];

    return AnimatedOpacity(
      opacity: _fadingOut ? 0 : 1,
      duration: const Duration(milliseconds: 300),
      child: Container(
        key: ValueKey(widget.todo.id),
        margin: const EdgeInsets.only(bottom: 10),
        child: QvButton(
          buttonColor: ButtonColor.surfaceContainer,
          onTap: () async {
            setState(() {
              isHighlighted = true;
            });
            await Future.delayed(const Duration(milliseconds: 150));
            if (mounted) {
              setState(() {
                isHighlighted = false;
              });
              await EditTodoPage.show(context, widget.todo);
              // The edit sheet can change fields (difficulty, due date,
              // habit/streak state, etc.) that this list needs to reflect
              // immediately, not just completion toggling.
              todoCubit.loadCharacter();
            }
          },
          child: Material(
            color: Colors.transparent,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTapUp: (_) async {
                    final isMultiCheck = widget.todo.isHabit &&
                        widget.todo.allowsMultipleCompletions;
                    final isCompletingNow = !widget.todo.isCompleted;
                    // Multi-check habits never "un-complete" via a tap —
                    // every tap on one is a fresh completion attempt, same
                    // as a normal todo/single-check habit going incomplete
                    // -> complete.
                    final isEarningAttempt = isMultiCheck || isCompletingNow;

                    Future<void> complete() async {
                      if (!isMultiCheck && isCompletingNow) {
                        setState(() => _fadingOut = true);
                        await Future.delayed(const Duration(milliseconds: 300));
                        if (!mounted) return;
                      }
                      final apEarned = widget.todo.isHabit
                          ? await todoCubit.completeHabitOnce(widget.todo)
                          : await todoCubit.toggleCompletion(widget.todo);
                      if (apEarned > 0 && mounted) {
                        showApToast(context, apEarned);
                      }
                    }

                    if (isEarningAttempt && !todoCubit.state.isInActiveCombat) {
                      await QvConfirmationModal.showModal(
                        context,
                        title: 'Not in combat',
                        description: "You're not in combat right now, so "
                            "completing this task won't earn any AP. "
                            "Complete it anyway?",
                        confirmLabel: 'Complete Anyway',
                        onConfirm: complete,
                      );
                    } else {
                      await complete();
                    }
                  },
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      // Bubble: lines the checkbox up with the title's
                      // own centre line.
                      padding: bubble
                          ? const EdgeInsets.fromLTRB(16, 13, 14, 13)
                          : const EdgeInsets.all(16),
                      child: widget.todo.isHabit &&
                              widget.todo.allowsMultipleCompletions
                          ? MultiCheckIndicator(
                              count: widget.todo.completionsInCurrentPeriod,
                            )
                          : QvCheckBox(
                              width: 24,
                              height: 24,
                              isChecked: widget.todo.isCompleted,
                            ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: bubble
                        ? const EdgeInsets.only(top: 14, bottom: 12)
                        : const EdgeInsets.only(top: 16, bottom: 16),
                    child: Column(
                      // Bubble sets tight line heights below, so title
                      // and description sit close and the chips get the
                      // larger gap.
                      spacing: bubble ? 5 : 6,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.todo.name,
                          softWrap: true,
                          // Bubble: Jersey has a single weight, and
                          // synthesized bold smears it, so hierarchy
                          // comes from size instead.
                          style: (bubble
                                  ? QvTextStyles.detail
                                  : QvTextStyles.itemTitle)
                              .copyWith(
                            height: bubble ? 1.1 : null,
                            color: widget.todo.isCompleted
                                ? colorScheme.onSurface.withValues(alpha: 0.5)
                                : colorScheme.onSurface,
                          ),
                        ),
                        if (widget.todo.description.isNotEmpty)
                          Text(
                            widget.todo.description,
                            softWrap: true,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: QvTextStyles.body.copyWith(
                                height: bubble ? 1.1 : null,
                                color: colorScheme.onSurface
                                    .withValues(alpha: 0.5)),
                          ),
                        if (bubble && chips.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3, right: 12),
                            child: Wrap(
                                spacing: 6, runSpacing: 6, children: chips),
                          ),
                        if (!bubble)
                          Row(
                            children: [
                              if (widget.todo.isHabit)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Symbols.local_fire_department,
                                      color: colorScheme.primary,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '${widget.todo.currentStreak}',
                                      style: QvTextStyles.caption.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                ),
                              if (widget.todo.difficulty !=
                                  DifficultyLevel.trivial)
                                Icon(
                                  Symbols.trophy,
                                  color: widget.todo.difficulty.color,
                                  size: 18,
                                ),
                              const SizedBox(width: 6),
                              if (widget.todo.dueDate != null)
                                Text(
                                  DataFormatters.formatDateTime(
                                      widget.todo.dueDate!,
                                      widget.todo.hasTime),
                                  style: QvTextStyles.body.copyWith(
                                    color: isPastDue
                                        ? colorScheme.error
                                        : colorScheme.onSurface
                                            .withValues(alpha: 0.5),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// A small inset pill holding one piece of a to-do's metadata (streak,
// difficulty, due date) — the Soft Bubble style's version of the plain
// icon/text row.
class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color? labelColor;

  const _MetaChip({
    required this.icon,
    required this.label,
    required this.color,
    this.labelColor,
  });

  @override
  Widget build(BuildContext context) {
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.surfaceColors,
      kind: QvPixelBoxKind.inset,
      padding: const EdgeInsets.fromLTRB(7, 4, 9, 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 14, fill: 1),
          const SizedBox(width: 4),
          Text(
            label,
            style: QvTextStyles.body.copyWith(
              color: labelColor ?? color,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class MultiCheckIndicator extends StatelessWidget {
  final int count;
  const MultiCheckIndicator({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context);
    if (style != null && style.bubbleLayout) {
      // A small primary-colored "add one" bubble with the running count
      // under it.
      final theme = context.watch<ThemeCubit>().state.theme;
      return SizedBox(
        width: 24,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: QvPixelBox(
                style: style.withRadius(4),
                colors: theme.primaryColors,
                compact: true,
                child: Center(
                  child: Icon(Symbols.add_rounded,
                      size: 18, weight: 900, color: colorScheme.onPrimary),
                ),
              ),
            ),
            Text(
              '$count',
              style: QvTextStyles.body
                  .copyWith(color: colorScheme.onSurface, height: 1),
            ),
          ],
        ),
      );
    }
    return SizedBox(
      width: 24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Symbols.add,
            size: 20,
            weight: 700,
            color: colorScheme.onSurface,
          ),
          Text(
            '$count',
            style: QvTextStyles.caption.copyWith(
                fontWeight: FontWeight.bold, color: colorScheme.onSurface),
          ),
        ],
      ),
    );
  }
}
