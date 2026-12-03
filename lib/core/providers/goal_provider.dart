import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/goal_model.dart';
import '../backup/backup_codec.dart';
import '../db/sqlite_helper.dart';
import 'today_provider.dart';

final databaseProvider = Provider<SQLiteHelper>((ref) {
  return SQLiteHelper.instance;
});

class MandalartBoardsNotifier extends StateNotifier<AsyncValue<List<MandalartBoard>>> {
  final SQLiteHelper _db;
  final Ref _ref;

  MandalartBoardsNotifier(this._db, this._ref) : super(const AsyncValue.loading()) {
    loadBoards();
  }

  // 초기 상태만 loading. 갱신 중에는 기존 목록을 유지해 스크롤 위치가 초기화되지 않음
  Future<void> loadBoards() async {
    try {
      final boards = await _db.readAllMandalartBoards();
      state = AsyncValue.data(boards);
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> createBoard(MandalartBoard board) async {
    try {
      await _db.createMandalartBoard(board);
      await loadBoards();
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  Future<void> updateBoard(MandalartBoard board) async {
    try {
      await _db.updateMandalartBoard(board);
      await loadBoards();
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
    }
  }

  /// 백업 JSON. 실패는 목록 상태로 바꾸지 않고 호출한 화면으로 던진다.
  Future<String> exportJson() async =>
      encodeBackup(await _db.readAllBoardsFull());

  /// [decodeBackup]으로 읽은 보드를 넣는다. 교체했으면 열린 보드는 지워졌으므로 비운다.
  Future<void> importBoards(List<MandalartBoard> boards, {required bool replace}) async {
    await _db.importBoards(boards, replace: replace);
    if (replace) _ref.read(currentBoardProvider.notifier).clearBoard();
    await loadBoards();
  }

  /// 지운 보드를 체크리스트까지 돌려준다(되돌리기에 쓴다). 이미 없던 보드면 null.
  /// 실패하면 목록을 오류 상태로 두고 호출한 화면으로 던진다.
  Future<MandalartBoard?> deleteBoard(int id) async {
    try {
      final snapshot = await _db.readMandalartBoard(id);
      await _db.deleteMandalartBoard(id);
      await loadBoards();
      return snapshot;
    } catch (e, stack) {
      state = AsyncValue.error(e, stack);
      rethrow;
    }
  }

  /// [deleteBoard]가 돌려준 보드를 다시 넣는다. id는 새로 발급되므로 새 id를 돌려준다.
  /// 실패는 호출한 화면으로 던진다.
  Future<int?> restoreBoard(MandalartBoard board) async {
    final ids = await _db.importBoards([board], replace: false);
    await loadBoards();
    return ids.firstOrNull;
  }
}

final mandalartBoardsProvider =
    StateNotifierProvider<MandalartBoardsNotifier, AsyncValue<List<MandalartBoard>>>((ref) {
  final db = ref.watch(databaseProvider);
  return MandalartBoardsNotifier(db, ref);
});

class CurrentBoardNotifier extends StateNotifier<MandalartBoard?> {
  final SQLiteHelper _db;
  final Ref _ref;

  CurrentBoardNotifier(this._db, this._ref) : super(null);

  Future<void> loadBoard(int id) async {
    final board = await _db.readMandalartBoard(id);
    state = board;
  }

  void setBoard(MandalartBoard board) {
    state = board;
  }

  void clearBoard() {
    state = null;
  }

  Future<void> updateGoalText(int goalId, String title, String? description) =>
      _writeAndRefresh(() => _db.updateGoalText(goalId, title, description));

  Future<void> updateBoardText(String centerGoal, String? description) {
    final board = state;
    if (board == null) return Future.value();
    return _writeAndRefresh(
      () => _db.updateMandalartBoard(
        board.copyWith(
          centerGoal: centerGoal,
          description: description,
          clearDescription: description == null,
          updatedAt: DateTime.now(),
        ),
      ),
    );
  }

  /// 비우기 전의 칸(체크리스트 포함)을 돌려준다(되돌리기에 쓴다). 저장 실패는 호출한 쪽으로 전달한다.
  Future<Goal?> clearGoal(int goalId) async {
    final snapshot = state?.subGoals.where((g) => g.id == goalId).firstOrNull;
    await _writeAndRefresh(() => _db.clearGoal(goalId));
    return snapshot;
  }

  /// 되돌릴 칸은 자기 id를 갖고 있으므로 열린 보드가 없어도 쓴다.
  Future<void> restoreGoal(Goal goal) async {
    await _db.restoreGoal(goal);
    final boardId = state?.id;
    if (boardId != null) state = await _db.readMandalartBoard(boardId);
    await _ref.read(mandalartBoardsProvider.notifier).loadBoards();
  }

  Future<void> setGoalDueDate(int goalId, DateTime? date) =>
      _writeAndRefresh(() => _db.setGoalDueDate(goalId, date));

  Future<void> setGoalCompleted(int goalId, bool isCompleted) =>
      _writeAndRefresh(() => _db.setGoalCompleted(goalId, isCompleted));

  Future<void> addChecklistItem(int goalId, String title) =>
      _writeAndRefresh(() => _db.addChecklistItem(goalId, title));

  Future<void> setChecklistItemDone(ChecklistItem item, bool isDone) =>
      _writeAndRefresh(() => _db.setChecklistItemDone(item, isDone));

  Future<void> deleteChecklistItem(ChecklistItem item) =>
      _writeAndRefresh(() => _db.deleteChecklistItem(item));

  /// 저장 후 현재 보드와 홈 목록을 함께 갱신한다. 저장 실패는 호출한 쪽으로 전달한다.
  Future<void> _writeAndRefresh(Future<void> Function() write) async {
    final boardId = state?.id;
    if (boardId == null) return;

    await write();
    state = await _db.readMandalartBoard(boardId);
    await _ref.read(mandalartBoardsProvider.notifier).loadBoards();
  }
}

final currentBoardProvider = StateNotifierProvider<CurrentBoardNotifier, MandalartBoard?>((ref) {
  final db = ref.watch(databaseProvider);
  return CurrentBoardNotifier(db, ref);
});

/// 이번 달에 완료 표시한 개수. 보드 목록이 다시 읽히거나(모든 저장 뒤) 달이 바뀌면 다시 센다.
/// 완료 기록이 아니라 지금도 완료 상태인 것만 센다(완료를 풀거나 칸·보드를 지우면 빠진다).
final monthlyCompletedProvider = FutureProvider<int>((ref) {
  ref.watch(mandalartBoardsProvider);
  final today = ref.watch(todayProvider);
  return ref
      .watch(databaseProvider)
      .countCompletedSince(DateTime(today.year, today.month));
});
