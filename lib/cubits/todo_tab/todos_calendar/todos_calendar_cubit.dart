import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/todo_tab/todos_calendar/todos_calendar_state.dart';

class TodosCalendarCubit extends Cubit<TodosCalendarState> {
  TodosCalendarCubit() : super(TodosCalendarState());

  void selectDate(DateTime date) {
    emit(state.copyWith(
      selectedDate: DateTime(date.year, date.month, date.day),
    ));
  }

  /// Moves the selection by whole weeks, keeping the displayed month in
  /// step with it (used by the one-week strip).
  void stepWeek(int delta) {
    final d = state.selectedDate;
    final next = DateTime(d.year, d.month, d.day + 7 * delta);
    emit(state.copyWith(
      selectedDate: next,
      displayedMonth: DateTime(next.year, next.month, 1),
    ));
  }

  /// Brings the displayed month back to the one holding the selection.
  void showSelectedMonth() {
    final d = state.selectedDate;
    emit(state.copyWith(displayedMonth: DateTime(d.year, d.month, 1)));
  }

  void changeMonth(int delta) {
    final newMonth = DateTime(
      state.displayedMonth.year,
      state.displayedMonth.month + delta,
      1,
    );
    emit(state.copyWith(displayedMonth: newMonth));
  }
}
