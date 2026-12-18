import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/todo_tab/todos_calendar/todos_calendar_cubit.dart';
import 'package:questvale/cubits/todo_tab/todos_calendar/todos_calendar_state.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/combat_status_card.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_cubit.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_item.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_state.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/ui_style/ui_style_scope.dart';

// Rendered inline in TodosOverviewView when viewMode is calendar — no
// Scaffold/QvAppBar of its own, so the three-dot menu stays put and swapping
// back to the list is just another state change, not a page pop.
class TodosCalendarBody extends StatefulWidget {
  const TodosCalendarBody({super.key});

  @override
  State<TodosCalendarBody> createState() => _TodosCalendarBodyState();
}

class _TodosCalendarBodyState extends State<TodosCalendarBody> {
  // Soft Bubble shows one week by default, so the day's tasks get most of
  // the page; tapping the month label opens the full month.
  bool _monthOpen = false;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final pixelStyle = QvPixelStyleScope.of(context);
    final bubble = UiStyleScope.isBubble(context);

    return BlocBuilder<TodosOverviewCubit, TodosOverviewState>(
      builder: (context, overviewState) {
        return BlocBuilder<TodosCalendarCubit, TodosCalendarState>(
          builder: (context, calendarState) {
            final dueDates = <DateTime>{
              for (final todo in overviewState.todos)
                if (todo.dueDate != null)
                  DateTime(todo.dueDate!.year, todo.dueDate!.month,
                      todo.dueDate!.day),
            };
            final selectedDayTodos = overviewState.todos.where((todo) {
              if (todo.dueDate == null) return false;
              final d = todo.dueDate!;
              return d.year == calendarState.selectedDate.year &&
                  d.month == calendarState.selectedDate.month &&
                  d.day == calendarState.selectedDate.day;
            }).toList();

            final cubit = context.read<TodosCalendarCubit>();
            final weekOnly = bubble && !_monthOpen;
            final calendar = QvMonthCalendar(
              displayedMonth: calendarState.displayedMonth,
              selectedDate: calendarState.selectedDate,
              markedDates: dueDates,
              weekOnly: weekOnly,
              cellAspectRatio: bubble ? 1.25 : 1,
              onHeaderTap: bubble
                  ? () {
                      if (_monthOpen) cubit.showSelectedMonth();
                      setState(() => _monthOpen = !_monthOpen);
                    }
                  : null,
              onMonthChanged: weekOnly ? cubit.stepWeek : cubit.changeMonth,
              onDateSelected: cubit.selectDate,
              // Bubble: the calendar sits on a raised card, so its own
              // recessed pieces use the dark page colour.
              insetType: bubble
                  ? QvInsetBackgroundType.surface
                  : QvInsetBackgroundType.secondary,
            );
            return Column(
              children: [
                if (bubble && pixelStyle != null) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(10, 10, 10, 0),
                    child: CompactVitalsRow(),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                    child: QvPixelBox(
                      style: pixelStyle,
                      colors: context
                          .watch<ThemeCubit>()
                          .state
                          .theme
                          .surfaceContainerColors,
                      padding: EdgeInsets.fromLTRB(
                          4,
                          6,
                          4,
                          6 +
                              (pixelStyle.lip + pixelStyle.shadow) *
                                  pixelStyle.px),
                      child: AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                        alignment: Alignment.topCenter,
                        child: calendar,
                      ),
                    ),
                  ),
                ] else ...[
                  calendar,
                  const SizedBox(height: 8),
                  Container(height: 1, color: colorScheme.secondary),
                ],
                Expanded(
                  child: selectedDayTodos.isEmpty
                      ? Center(
                          child: Text(
                            'Nothing due this day',
                            style: (bubble ? QvType.body : QvTextStyles.body)
                                .copyWith(
                                    color: colorScheme.onSurface
                                        .withValues(alpha: 0.5)),
                          ),
                        )
                      : QvFadingScrollable(
                          child: ListView.builder(
                            padding: EdgeInsets.symmetric(
                                horizontal: bubble ? 10 : 6, vertical: 10),
                            itemCount: selectedDayTodos.length,
                            itemBuilder: (context, index) => TodosOverviewItem(
                                key: ValueKey(selectedDayTodos[index].id),
                                todo: selectedDayTodos[index]),
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
