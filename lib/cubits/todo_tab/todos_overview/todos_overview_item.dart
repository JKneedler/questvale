import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_cubit.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/cubits/todo_tab/edit_todo/edit_todo_page.dart';
import 'package:questvale/widgets/qv_ap_toast.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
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
    final dimmed = colorScheme.onSurface.withValues(alpha: 0.5);
    final chips = <Widget>[
      if (widget.todo.isHabit)
        _MetaChip(
          icon: GameIcons.flame,
          label: '${widget.todo.currentStreak}',
          color: colorScheme.primary,
        ),
      if (widget.todo.difficulty != DifficultyLevel.trivial)
        _MetaChip(
          icon: GameIcons.trophy,
          label: widget.todo.difficulty.name,
          color: difficultyIconColor(context, widget.todo.difficulty),
          labelColor: dimmed,
        ),
      if (widget.todo.dueDate != null)
        _MetaChip(
          icon: GameIcons.calendarDay,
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
                      if (!mounted) return;
                      if (apEarned.amount > 0) {
                        showApToast(context, apEarned.amount);
                      }
                      if (apEarned.bankFull) {
                        showMessageToast(
                          context,
                          apEarned.amount > 0
                              ? 'AP full. The rest was lost.'
                              : 'AP full. Spend some to earn more.',
                        );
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
                      // Lines the checkbox up with the title's
                      // own centre line.
                      padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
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
                    padding: const EdgeInsets.only(top: 14, bottom: 12),
                    child: Column(
                      // Tight line heights are set below, so title
                      // and description sit close and the chips get the
                      // larger gap.
                      spacing: 5,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.todo.name,
                          softWrap: true,
                          // Jersey has a single weight, and
                          // synthesized bold smears it, so hierarchy
                          // comes from size instead.
                          style: QvType.body.copyWith(
                            height: 1.1,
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
                            style: QvType.small.copyWith(
                                height: 1.1,
                                color: colorScheme.onSurface
                                    .withValues(alpha: 0.5)),
                          ),
                        if (chips.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3, right: 12),
                            child: Wrap(
                                spacing: 6, runSpacing: 6, children: chips),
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
// difficulty, due date).
class _MetaChip extends StatelessWidget {
  final QvIconData icon;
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
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      padding: const EdgeInsets.fromLTRB(7, 4, 9, 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          QvIcon(icon, color: color, size: 12),
          const SizedBox(width: 4),
          Text(
            label,
            style: QvType.small.copyWith(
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
    const style = QvPixelStyle.standard;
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
                child: QvIcon(QvIcons.plus,
                    size: 16, color: colorScheme.onPrimary),
              ),
            ),
          ),
          Text(
            '$count',
            style:
                QvType.small.copyWith(color: colorScheme.onSurface, height: 1),
          ),
        ],
      ),
    );
  }
}
