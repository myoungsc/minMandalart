import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mandalart/core/ads/ads.dart';
import 'package:mandalart/core/backup/backup_codec.dart';
import 'package:mandalart/core/db/sqlite_helper.dart';
import 'package:mandalart/core/notifications/reminder_service.dart';
import 'package:mandalart/core/providers/goal_provider.dart';
import 'package:mandalart/core/providers/today_provider.dart';
import 'package:mandalart/core/theme/app_theme.dart';
import 'package:mandalart/core/widgets/mm_widgets.dart';
import 'package:mandalart/models/goal_model.dart';
import 'package:mandalart/screens/backup_screen.dart';
import 'package:mandalart/screens/board_screen.dart';
import 'package:mandalart/screens/home_screen.dart';
import 'package:mandalart/screens/settings_screen.dart';
import 'package:mandalart/screens/share_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 실제 알림을 걸지 않고 호출만 센다.
class _FakeReminder implements ReminderService {
  bool grant = true;
  int permissionRequests = 0;
  final scheduled = <TimeOfDay>[];
  int cancels = 0;

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return grant;
  }

  @override
  Future<bool> hasPermission() async => grant;

  @override
  Future<void> schedule(
    TimeOfDay time, {
    required String title,
    required String body,
    required String channelName,
  }) async {
    scheduled.add(time);
  }

  @override
  Future<void> cancel() async => cancels++;
}

/// 메모리에서 SQLiteHelper와 같은 규칙으로 동작하는 가짜 DB.
class _FakeDb implements SQLiteHelper {
  final boards = <MandalartBoard>[];
  int _nextId = 100;
  bool failRead = false;
  bool failWrite = false;

  Goal _goal(int id) =>
      boards.expand((b) => b.subGoals).firstWhere((g) => g.id == id);

  void _replaceGoal(Goal goal) {
    for (int i = 0; i < boards.length; i++) {
      final goals = boards[i].subGoals;
      final index = goals.indexWhere((g) => g.id == goal.id);
      if (index >= 0) {
        boards[i] = boards[i].copyWith(
          subGoals: [...goals]..[index] = goal,
        );
      }
    }
  }

  Goal _syncProgress(Goal goal, List<ChecklistItem> items) {
    final done = items.where((i) => i.isDone).length;
    final progress = items.isEmpty ? 0 : done * 100 ~/ items.length;
    return _withProgress(goal.copyWith(checklistItems: items), progress);
  }

  /// DB의 _progressSet과 같은 규칙: 처음 100이 될 때만 지금 시각, 이미 100이면 유지, 100 미만이면 null.
  Goal _withProgress(Goal goal, int progress) => progress < 100
      ? goal.copyWith(progress: progress, clearCompletedAt: true)
      : goal.copyWith(
          progress: progress,
          completedAt: goal.progress >= 100 ? goal.completedAt : DateTime.now(),
        );

  @override
  Future<List<MandalartBoard>> readAllMandalartBoards() async {
    if (failRead) throw Exception('read failed');
    return [...boards];
  }

  @override
  Future<MandalartBoard?> readMandalartBoard(int id) async =>
      boards.where((b) => b.id == id).firstOrNull;

  @override
  Future<int> createBoardWithEmptyGoals(MandalartBoard board) async {
    final id = _nextId++;
    boards.insert(
      0,
      board.copyWith(
        id: id,
        subGoals: [
          for (int p = 0; p < 8; p++)
            Goal(
              id: _nextId++,
              title: '',
              parentId: id,
              position: p,
              createdAt: board.createdAt,
            ),
        ],
      ),
    );
    return id;
  }

  @override
  Future<int> updateMandalartBoard(MandalartBoard board) async {
    boards[boards.indexWhere((b) => b.id == board.id)] = board;
    return 1;
  }

  @override
  Future<int> deleteMandalartBoard(int id) async {
    if (failWrite) throw Exception('write failed');
    boards.removeWhere((b) => b.id == id);
    return 1;
  }

  @override
  Future<void> updateGoalText(int goalId, String title, String? description) async {
    _replaceGoal(
      _goal(goalId).copyWith(
        title: title,
        description: description,
        clearDescription: description == null,
      ),
    );
  }

  @override
  Future<void> clearGoal(int goalId) async {
    if (failWrite) throw Exception('write failed');
    _replaceGoal(
      _goal(goalId).copyWith(
        title: '',
        clearDescription: true,
        progress: 0,
        clearDueDate: true,
        clearCompletedAt: true,
        checklistItems: const [],
      ),
    );
  }

  @override
  Future<void> restoreGoal(Goal goal) async => _replaceGoal(goal);

  @override
  Future<void> setGoalDueDate(int goalId, DateTime? date) async {
    _replaceGoal(_goal(goalId).copyWith(dueDate: date, clearDueDate: date == null));
  }

  @override
  Future<void> setGoalCompleted(int goalId, bool isCompleted) async {
    final goal = _goal(goalId);
    if (goal.checklistItems.isNotEmpty) return;
    _replaceGoal(_withProgress(goal, isCompleted ? 100 : 0));
  }

  @override
  Future<int> addChecklistItem(int goalId, String title) async {
    final goal = _goal(goalId);
    final id = _nextId++;
    _replaceGoal(
      _syncProgress(goal, [
        ...goal.checklistItems,
        ChecklistItem(
          id: id,
          goalId: goalId,
          title: title,
          position: goal.checklistItems.length,
          createdAt: DateTime(2026),
        ),
      ]),
    );
    return id;
  }

  @override
  Future<void> setChecklistItemDone(ChecklistItem item, bool isDone) async {
    final goal = _goal(item.goalId);
    _replaceGoal(
      _syncProgress(goal, [
        for (final i in goal.checklistItems)
          if (i.id == item.id)
            ChecklistItem(
              id: i.id,
              goalId: i.goalId,
              title: i.title,
              isDone: isDone,
              position: i.position,
              createdAt: i.createdAt,
              completedAt: !isDone
                  ? null
                  : i.isDone
                      ? i.completedAt
                      : DateTime.now(),
            )
          else
            i,
      ]),
    );
  }

  @override
  Future<void> deleteChecklistItem(ChecklistItem item) async {
    final goal = _goal(item.goalId);
    _replaceGoal(
      _syncProgress(goal, goal.checklistItems.where((i) => i.id != item.id).toList()),
    );
  }

  @override
  Future<List<MandalartBoard>> readAllBoardsFull() async => [...boards];

  @override
  Future<int> countCompletedSince(DateTime from) async {
    final now = DateTime.now();
    bool since(DateTime? at) => at != null && !at.isBefore(from) && !at.isAfter(now);
    var count = 0;
    for (final goal in boards.expand((b) => b.subGoals)) {
      count += goal.checklistItems.where((i) => since(i.completedAt)).length;
      if (goal.checklistItems.isEmpty && since(goal.completedAt)) count++;
    }
    return count;
  }

  @override
  Future<List<int>> importBoards(List<MandalartBoard> boards, {required bool replace}) async {
    if (replace) this.boards.clear();
    final ids = <int>[];
    for (final board in boards) {
      final boardId = _nextId++;
      ids.add(boardId);
      this.boards.add(
        board.copyWith(
          id: boardId,
          subGoals: [
            for (final goal in board.subGoals)
              goal.copyWith(id: _nextId++, parentId: boardId),
          ],
        ),
      );
    }
    return ids;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 제목 있는 칸 하나(position)와 빈 칸 7개를 가진 보드.
MandalartBoard _board({
  int id = 1,
  String title = 'Center',
  String? description,
  int position = 0,
  int progress = 80,
  DateTime? dueDate,
}) {
  final now = DateTime(2026);
  return MandalartBoard(
    id: id,
    centerGoal: title,
    description: description,
    createdAt: now,
    subGoals: [
      for (int p = 0; p < 8; p++)
        Goal(
          id: id * 10 + p,
          title: p == position ? 'Old' : '',
          description: p == position ? 'Old memo' : null,
          parentId: id,
          position: p,
          progress: p == position ? progress : 0,
          createdAt: now,
          dueDate: p == position ? dueDate : null,
        ),
    ],
  );
}

void main() {
  late _FakeDb db;
  late _FakeReminder reminder;

  Future<void> pumpApp(
    WidgetTester tester, {
    List<MandalartBoard> boards = const [],
    double width = 500,
    ThemeMode theme = ThemeMode.light,
  }) async {
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    db = _FakeDb()..boards.addAll(boards);
    reminder = _FakeReminder();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        adsEnabledProvider.overrideWithValue(false),
        reminderServiceProvider.overrideWithValue(reminder),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: theme,
          builder: dismissKeyboardOnTap,
          home: const HomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openBoard(WidgetTester tester, {String title = 'Center'}) =>
      tapAndSettle(tester, find.text(title).first);

  Goal savedGoal() => db.boards.first.subGoals.first;

  Finder sheetField() => find.byType(TextField).first;

  group('홈', () {
    testWidgets('보드가 없으면 빈 상태에서 새 보드를 만들 수 있다', (tester) async {
      await pumpApp(tester);
      expect(find.text('home.empty_title'), findsOneWidget);

      await tapAndSettle(tester, find.text('home.first_board'));
      expect(find.text('new.title'), findsOneWidget);
    });

    testWidgets('불러오기에 실패하면 오류를 보여 주고 다시 시도할 수 있다', (tester) async {
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      db = _FakeDb()..failRead = true;
      final container = ProviderContainer(
        overrides: [
        databaseProvider.overrideWithValue(db),
        adsEnabledProvider.overrideWithValue(false),
      ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('home.error_title'), findsOneWidget);

      db
        ..failRead = false
        ..boards.add(_board());
      await tapAndSettle(tester, find.text('home.retry'));
      expect(find.text('Center'), findsOneWidget);
    });

    testWidgets('카드 메뉴로 보드를 삭제하면 확인 후 사라진다', (tester) async {
      await pumpApp(tester, boards: [_board()]);

      await tapAndSettle(tester, find.byIcon(Icons.more_vert_rounded));
      await tapAndSettle(tester, find.text('board.menu_delete'));
      expect(find.text('board.delete_title'), findsOneWidget);
      await tapAndSettle(tester, find.text('common.cancel'));
      expect(db.boards, hasLength(1));

      await tapAndSettle(tester, find.byIcon(Icons.more_vert_rounded));
      await tapAndSettle(tester, find.text('board.menu_delete'));
      await tapAndSettle(tester, find.text('board.delete_cta'));
      expect(db.boards, isEmpty);
      expect(find.text('home.empty_title'), findsOneWidget);
      expect(find.text('board.deleted'), findsOneWidget);
    });
  });

  group('홈 요약', () {
    testWidgets('완료가 없으면 이번 달 완료 줄이 없다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      expect(find.text('home.monthly_done'), findsNothing);
    });

    testWidgets('완료 토글을 켜면 홈에 이번 달 완료가 보이고, 풀면 사라진다', (tester) async {
      Future<void> toggleAndGoHome() async {
        await openBoard(tester);
        await tapAndSettle(tester, find.text('Old'));
        await tapAndSettle(tester, find.byType(Switch));
        await tapAndSettle(tester, find.text('common.done'));
        await tapAndSettle(tester, find.byIcon(Icons.arrow_back_rounded));
      }

      await pumpApp(tester, boards: [_board(progress: 0)]);

      await toggleAndGoHome();
      expect(savedGoal().completedAt, isNotNull);
      expect(find.text('home.monthly_done'), findsOneWidget);

      await toggleAndGoHome();
      expect(savedGoal().completedAt, isNull);
      expect(find.text('home.monthly_done'), findsNothing);
    });

    DateTime inDays(int days) => DateTime.now().add(Duration(days: days));

    /// 칸 [titles]에 모두 같은 마감일을 준 보드.
    MandalartBoard dueBoard(int id, List<String> titles, int days, {String? name}) {
      final board = _board(id: id, title: name ?? 'Board$id');
      return board.copyWith(
        subGoals: [
          for (final g in board.subGoals)
            g.position < titles.length
                ? g.copyWith(title: titles[g.position], progress: 0, dueDate: inDays(days))
                : g,
        ],
      );
    }

    testWidgets('마감이 2일 남은 칸이 마감 임박에 보이고, 누르면 그 보드가 열린다', (tester) async {
      await pumpApp(tester, boards: [_board(dueDate: inDays(2))]);

      expect(find.text('home.due_soon'), findsOneWidget);
      expect(find.text('Old'), findsOneWidget);
      expect(find.text('board.days_left'), findsOneWidget);

      await tapAndSettle(tester, find.text('Old'));
      expect(find.text('board.share'), findsOneWidget);
    });

    testWidgets('마감이 30일 뒤이거나 완료한 칸은 마감 임박에 없다', (tester) async {
      await pumpApp(
        tester,
        boards: [
          _board(dueDate: inDays(30)),
          _board(id: 2, title: 'Done', progress: 100, dueDate: inDays(1)),
        ],
      );
      expect(find.text('home.due_soon'), findsNothing);
    });

    testWidgets('대상이 4개면 3줄만 보이고 외 N개가 보인다', (tester) async {
      await pumpApp(
        tester,
        boards: [dueBoard(1, ['A', 'B'], 1), dueBoard(2, ['C', 'D'], 2)],
      );

      expect(find.text('home.due_more'), findsOneWidget);
      expect(find.text('board.days_left'), findsNWidgets(3));
      expect(find.text('D'), findsNothing);
    });

    testWidgets('마감이 지난 행은 오류 색으로 표시한다', (tester) async {
      await pumpApp(tester, boards: [_board(dueDate: inDays(-2))]);

      final label = tester.widget<Text>(find.text('board.days_over'));
      expect(label.style?.color, MmColors.light.error);
    });

    for (final width in [320.0, 360.0, 1000.0]) {
      testWidgets('폭 $width에서 긴 제목과 보드 이름도 넘치지 않는다', (tester) async {
        await pumpApp(
          tester,
          width: width,
          boards: [
            dueBoard(1, ['가' * 40], -3, name: '나' * 40),
            dueBoard(2, ['W' * 40], 0, name: 'M' * 40),
          ],
        );
        expect(find.text('home.due_soon'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('키보드와 안전 영역', () {
    bool typing() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null;

    testWidgets('화면에서 빈 곳을 누르면 키보드가 내려간다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.text('home.first_board'));

      await tapAndSettle(tester, find.byType(TextField).first);
      expect(typing(), isTrue);
      await tapAndSettle(tester, find.text('common.description_optional'));
      expect(typing(), isFalse);
    });

    testWidgets('시트에서 빈 곳을 누르면 키보드만 내려가고 시트는 유지된다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tapAndSettle(tester, find.text('board.fill').first);

      await tapAndSettle(tester, sheetField());
      expect(typing(), isTrue);
      await tapAndSettle(tester, find.text('cell.memo_label'));
      expect(typing(), isFalse);
      expect(sheetField(), findsOneWidget);
    });

    testWidgets('새 보드의 만들기 버튼은 키보드 위로 올라온다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.text('home.first_board'));

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('new.create')).dy, lessThan(1300));

      final button = tester.getRect(find.byType(PrimaryButton));
      expect(button.left, 20);
      expect(button.right, 480);
    });

    testWidgets('키보드를 올린 낮은 화면에서도 새 보드가 넘치지 않는다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.text('home.first_board'));

      tester.view.physicalSize = const Size(800, 360);
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('화면 내용이 왼쪽 안전 영역을 침범하지 않는다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      tester.view.padding = const FakeViewPadding(left: 60);
      addTearDown(tester.view.resetPadding);
      await tester.pumpAndSettle();
      double left() => tester.getTopLeft(find.byType(SingleChildScrollView).last).dx;

      await tapAndSettle(tester, find.text('home.new_board'));
      expect(left(), 60);
      await tapAndSettle(tester, find.byIcon(Icons.close_rounded));

      await openBoard(tester);
      expect(left(), 60);

      // 공유 화면은 이미지를 만드는 동안 로딩 표시가 계속 돌아 settle을 쓸 수 없다.
      await tester.tap(find.text('board.share'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(left(), 60);
    });
  });

  group('새 보드', () {
    testWidgets('비어 있으면 오류, 입력하면 보드로 이동하고 뒤로 가면 홈이다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.text('home.first_board'));

      await tapAndSettle(tester, find.text('new.create'));
      expect(find.text('new.error'), findsOneWidget);
      expect(db.boards, isEmpty);

      await tester.enterText(find.byType(TextField).first, '  Learn  ');
      await tester.pump();
      await tapAndSettle(tester, find.text('new.create'));

      expect(db.boards.single.centerGoal, 'Learn');
      expect(db.boards.single.subGoals, hasLength(8));
      expect(find.text('board.share'), findsOneWidget);
      expect(find.text('new.created'), findsOneWidget);

      await tapAndSettle(tester, find.byIcon(Icons.arrow_back_rounded));
      expect(find.text('home.my_boards'), findsOneWidget);
    });
  });

  group('보드 상세', () {
    testWidgets('칸은 목록 순서가 아니라 position 위치에 표시된다', (tester) async {
      final board = _board(position: 7);
      await pumpApp(
        tester,
        boards: [board.copyWith(subGoals: board.subGoals.reversed.toList())],
      );
      await openBoard(tester);

      final centerTile = find.descendant(
        of: find.byType(GridView),
        matching: find.text('Center'),
      );
      expect(
        tester.getCenter(find.text('Old')).dy,
        greaterThan(tester.getCenter(centerTile).dy),
      );
    });

    testWidgets('상태별로 글자로도 구분된다', (tester) async {
      await pumpApp(tester, boards: [_board(progress: 100)]);
      await openBoard(tester);
      expect(find.text('board.status_done'), findsOneWidget);
      expect(find.text('board.fill'), findsNWidgets(7));
    });

    testWidgets('채운 칸이 전부 완료면 진행률은 100%다', (tester) async {
      await pumpApp(tester, boards: [_board(progress: 100)]);
      await openBoard(tester);
      expect(find.text('100%'), findsOneWidget);
    });
  });

  group('칸 편집 시트', () {
    Future<void> openOldCell(WidgetTester tester, {int progress = 80}) async {
      await pumpApp(tester, boards: [_board(progress: progress)]);
      await openBoard(tester);
      await tapAndSettle(tester, find.text('Old'));
    }

    testWidgets('저장 대기 중 완료를 누르면 마지막 입력이 저장된다', (tester) async {
      await openOldCell(tester);

      await tester.enterText(sheetField(), 'New');
      await tapAndSettle(tester, find.text('common.done'));

      expect(savedGoal().title, 'New');
    });

    testWidgets('제목을 지운 채 닫아도 기존 제목과 진행률이 유지된다', (tester) async {
      await openOldCell(tester);

      await tester.enterText(sheetField(), '');
      await tester.pump();
      expect(find.text('cell.locked'), findsOneWidget);
      await tapAndSettle(tester, find.text('common.done'));

      expect(savedGoal().title, 'Old');
      expect(savedGoal().progress, 80);
    });

    testWidgets('자동 저장은 진행률을 덮어쓰지 않는다', (tester) async {
      await openOldCell(tester, progress: 0);
      await tester.enterText(find.byType(TextField).at(2), 'Step');
      await tester.pump();
      await tapAndSettle(tester, find.text('cell.add_button'));
      await tapAndSettle(tester, find.byType(Checkbox));
      expect(savedGoal().progress, 100);

      await tester.enterText(sheetField(), 'Renamed');
      await tester.pump(const Duration(milliseconds: 600));

      expect(savedGoal().title, 'Renamed');
      expect(savedGoal().progress, 100);
    });

    testWidgets('체크리스트 추가, 체크, 삭제에 진행률이 따라온다', (tester) async {
      await openOldCell(tester, progress: 0);

      for (final text in ['A', 'B']) {
        await tester.enterText(find.byType(TextField).at(2), text);
        await tester.pump();
        await tapAndSettle(tester, find.text('cell.add_button'));
      }
      expect(savedGoal().checklistItems.map((i) => i.title), ['A', 'B']);
      expect(find.byType(Switch), findsNothing);

      await tapAndSettle(tester, find.byType(Checkbox).first);
      expect(savedGoal().progress, 50);

      await tapAndSettle(tester, find.byIcon(Icons.close_rounded).last);
      expect(savedGoal().checklistItems.single.title, 'A');
      expect(savedGoal().progress, 100);
    });

    testWidgets('체크리스트가 없으면 완료 토글을 쓸 수 있다', (tester) async {
      await openOldCell(tester, progress: 0);

      await tapAndSettle(tester, find.byType(Switch));
      expect(savedGoal().progress, 100);

      await tapAndSettle(tester, find.byType(Switch));
      expect(savedGoal().progress, 0);
    });

    testWidgets('마감일을 정하면 칸에 남은 일수가 보이고, 지우면 사라진다', (tester) async {
      await openOldCell(tester);

      await tapAndSettle(tester, find.text('cell.due_date'));
      await tapAndSettle(tester, find.text('OK'));
      expect(savedGoal().dueDate, isNotNull);
      expect(find.text('board.due_today'), findsOneWidget);

      await tapAndSettle(tester, find.byTooltip('cell.due_clear'));
      expect(savedGoal().dueDate, isNull);
      expect(find.text('board.due_today'), findsNothing);
    });

    testWidgets('마감이 지난 칸도 날짜 선택 창이 열린다', (tester) async {
      final board = _board();
      await pumpApp(
        tester,
        boards: [
          board.copyWith(
            subGoals: [
              board.subGoals.first.copyWith(dueDate: DateTime(2020)),
              ...board.subGoals.skip(1),
            ],
          ),
        ],
      );
      await openBoard(tester);
      expect(find.text('board.days_over'), findsOneWidget);

      await tapAndSettle(tester, find.text('Old'));
      await tapAndSettle(tester, find.text('cell.due_date'));
      expect(find.text('OK'), findsOneWidget);
    });

    testWidgets('앱이 다시 앞으로 오면 오늘 날짜를 갱신하고, 닫힐 때 타이머를 남기지 않는다', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TodayRefresher(child: SizedBox()),
        ),
      );
      // 어제로 되돌려 두고 resume을 보내면 오늘로 돌아와야 한다.
      final today = container.read(todayProvider);
      // ignore: invalid_use_of_protected_member
      container.read(todayProvider.notifier).state = today.subtract(const Duration(days: 1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      expect(container.read(todayProvider), today);
    });

    testWidgets('빈 칸은 제목을 쓰기 전까지 잠겨 있고, 칸 비우기가 없다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tapAndSettle(tester, find.text('board.fill').first);

      expect(find.text('cell.locked'), findsOneWidget);
      expect(find.text('cell.clear'), findsNothing);

      await tester.tap(find.byType(Switch), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(db.boards.first.subGoals[1].progress, 0);

      await tester.enterText(sheetField(), 'First');
      await tester.pump();
      expect(find.text('cell.locked'), findsNothing);
      await tapAndSettle(tester, find.byType(Switch));

      expect(db.boards.first.subGoals[1].title, 'First');
      expect(db.boards.first.subGoals[1].progress, 100);
    });

    testWidgets('칸 비우기를 확인하면 내용이 지워지고, 대기 중 저장이 되살리지 않는다', (tester) async {
      await openOldCell(tester);

      await tester.enterText(sheetField(), 'Typing');
      await tester.pump();
      await tester.ensureVisible(find.text('cell.clear'));
      await tapAndSettle(tester, find.text('cell.clear'));
      await tapAndSettle(tester, find.text('cell.clear_cta'));
      await tester.pump(const Duration(seconds: 1));

      expect(savedGoal().title, '');
      expect(savedGoal().description, isNull);
      expect(savedGoal().progress, 0);
      expect(find.text('common.done'), findsNothing);
      expect(find.text('cell.cleared'), findsOneWidget);
    });

    testWidgets('칸 비우기를 취소하면 내용이 유지된다', (tester) async {
      await openOldCell(tester);

      await tester.ensureVisible(find.text('cell.clear'));
      await tapAndSettle(tester, find.text('cell.clear'));
      await tapAndSettle(tester, find.text('common.cancel'));

      expect(savedGoal().title, 'Old');
      expect(find.text('common.done'), findsOneWidget);
    });
  });

  group('중앙 목표 시트', () {
    testWidgets('비운 채 닫으면 오류를 보여 주고 닫히지 않는다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tapAndSettle(
        tester,
        find.descendant(of: find.byType(GridView), matching: find.text('Center')),
      );

      await tester.enterText(sheetField(), '');
      await tester.pump();
      await tapAndSettle(tester, find.text('common.done'));

      expect(find.text('center.error'), findsOneWidget);
      expect(find.text('center.sheet_label'), findsOneWidget);
      expect(db.boards.first.centerGoal, 'Center');
    });

    testWidgets('제목과 설명을 수정하고, 설명은 지울 수 있다', (tester) async {
      await pumpApp(tester, boards: [_board(description: 'Why')]);
      await openBoard(tester);
      await tapAndSettle(
        tester,
        find.descendant(of: find.byType(GridView), matching: find.text('Center')),
      );

      await tester.enterText(sheetField(), 'Renamed');
      await tester.enterText(find.byType(TextField).at(1), '');
      await tester.pump();
      await tapAndSettle(tester, find.text('common.done'));

      expect(db.boards.first.centerGoal, 'Renamed');
      expect(db.boards.first.description, isNull);
      expect(find.text('Renamed'), findsWidgets);
    });
  });

  group('공유', () {
    /// 이미지가 저장될 임시 폴더를 만들고 path_provider가 그 경로를 돌려주게 한다.
    Future<Directory> mockTempDir(WidgetTester tester) async {
      final dir = (await tester.runAsync(() => Directory.systemTemp.createTemp('share')))!;
      addTearDown(() => dir.deleteSync(recursive: true));
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path,
      );
      return dir;
    }

    /// 앱 쪽은 가상 시간, 이미지 생성은 실제 시간이 필요해 번갈아 진행한다.
    /// 전환 첫 프레임에 캡처하면 그려지지 않은 화면이라 실패한다.
    /// 파일이 생기고 공유 버튼이 켜질 때(화면이 생성 완료를 알았을 때)까지 기다린다.
    Future<File?> waitForImage(WidgetTester tester, Directory dir) async {
      File? image;
      bool ready() =>
          image != null &&
          tester
                  .widget<PrimaryButton>(
                    find.descendant(of: find.byType(ShareScreen), matching: find.byType(PrimaryButton)),
                  )
                  .onTap !=
              null;
      for (int i = 0; i < 100 && !ready(); i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(() async {
          await Future.delayed(const Duration(milliseconds: 20));
          final files = dir.listSync().whereType<File>();
          if (files.isNotEmpty && files.first.lengthSync() > 0) image = files.first;
        });
      }
      await tester.pump(const Duration(milliseconds: 100));
      return image;
    }

    ShareCard shareCard(WidgetTester tester) => tester.widget<ShareCard>(find.byType(ShareCard));

    testWidgets('화면 전환 뒤 1080×1080 이미지를 만들고 공유 버튼이 켜진다', (tester) async {
      final dir = await mockTempDir(tester);

      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tester.tap(find.text('board.share'));
      final image = await waitForImage(tester, dir);

      expect(find.textContaining('common.error'), findsNothing);
      expect(image, isNotNull, reason: '이미지 파일이 만들어져야 한다');
      final bytes = await tester.runAsync(() => image!.readAsBytes());
      final data = ByteData.sublistView(bytes!);
      expect(data.getUint32(16), 1080, reason: 'PNG 폭');
      expect(data.getUint32(20), 1080, reason: 'PNG 높이');
      // 라이트 테마에서는 밝은 이미지가 기본이다.
      expect(shareCard(tester).colors, MmColors.light);
    });

    testWidgets('어둡게를 고르면 어두운 팔레트로 다시 만든다', (tester) async {
      final dir = await mockTempDir(tester);

      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tester.tap(find.text('board.share'));
      expect(await waitForImage(tester, dir), isNotNull);

      // 이전 파일이 남아 있으면 다시 그려지기 전에 대기가 끝나므로 지워 두고 새 파일을 기다린다.
      await tester.runAsync(() async {
        for (final f in dir.listSync()) {
          f.deleteSync();
        }
      });
      await tester.tap(find.text('share.style_dark'));
      expect(await waitForImage(tester, dir), isNotNull);

      expect(find.textContaining('common.error'), findsNothing);
      expect(shareCard(tester).colors, MmColors.dark);
      final background = tester.widget<Container>(
        find.descendant(of: find.byType(ShareCard), matching: find.byType(Container)).first,
      );
      expect((background.decoration! as BoxDecoration).color, MmColors.dark.bg);
      // 진행 중 칸 글자는 어두운 배경에서도 보이게 ink 색이어야 한다.
      final cellTitle = tester.widget<Text>(
        find.descendant(of: find.byType(ShareCard), matching: find.text('Old')),
      );
      expect(cellTitle.style!.color, MmColors.dark.ink);
    });

    testWidgets('다크 테마에서는 어두운 이미지가 기본이다', (tester) async {
      final dir = await mockTempDir(tester);

      await pumpApp(tester, boards: [_board()], theme: ThemeMode.dark);
      await openBoard(tester);
      await tester.tap(find.text('board.share'));
      expect(await waitForImage(tester, dir), isNotNull);

      expect(shareCard(tester).colors, MmColors.dark);
    });
  });

  group('설정', () {
    testWidgets('각 행은 스크린리더에서 별도 요소다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester);
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));

      expect(find.bySemanticsLabel('settings.about'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^settings\.version')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('앱 버전을 패키지 정보에서 읽어 보여 준다', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'miniManda',
        packageName: 'test',
        version: '1.2.3',
        buildNumber: '9',
        buildSignature: '',
      );
      await pumpApp(tester);
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));

      expect(find.text('1.2.3 (9)'), findsOneWidget);
    });

    testWidgets('테마를 고르면 바로 적용된다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));
      expect(find.byType(SettingsScreen), findsOneWidget);

      await tapAndSettle(tester, find.text('settings.theme_dark'));
      // 테마 값은 settingsProvider가 갖고, 여기서는 앱이 깨지지 않는지만 본다.
      expect(find.text('settings.theme_dark'), findsOneWidget);

      await tapAndSettle(tester, find.text('settings.about'));
      expect(find.text('about.heading'), findsOneWidget);
    });

    Finder reminderSwitch() => find.byType(Switch);
    bool switchOn(WidgetTester tester) => tester.widget<Switch>(reminderSwitch()).value;

    testWidgets('알림을 켜면 권한을 묻고 한 번 예약하고, 끄면 한 번 취소한다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));
      expect(switchOn(tester), isFalse);
      expect(reminder.permissionRequests, 0);

      await tapAndSettle(tester, reminderSwitch());
      expect(switchOn(tester), isTrue);
      expect(reminder.permissionRequests, 1);
      expect(reminder.scheduled, [const TimeOfDay(hour: 21, minute: 0)]);
      expect(reminder.cancels, 0);

      // 끌 때는 권한을 다시 묻지 않는다.
      await tapAndSettle(tester, find.text('settings.reminder_enabled'));
      expect(switchOn(tester), isFalse);
      expect(reminder.permissionRequests, 1);
      expect(reminder.scheduled, hasLength(1));
      expect(reminder.cancels, 1);
    });

    testWidgets('권한을 거부하면 스위치가 꺼진 채로 남고 안내가 뜬다', (tester) async {
      await pumpApp(tester);
      reminder.grant = false;
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));

      await tapAndSettle(tester, reminderSwitch());
      expect(switchOn(tester), isFalse);
      expect(find.text('settings.reminder_denied'), findsOneWidget);
      expect(reminder.scheduled, isEmpty);
    });

    testWidgets('알림 시각은 켜져 있을 때만 고를 수 있고 바꾸면 다시 예약한다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));

      await tapAndSettle(tester, find.text('settings.reminder_time'));
      expect(find.byType(TimePickerDialog), findsNothing);

      await tapAndSettle(tester, reminderSwitch());
      await tapAndSettle(tester, find.text('settings.reminder_time'));
      expect(find.byType(TimePickerDialog), findsOneWidget);

      // 기본 21:00(오후 9시)에서 오전으로 바꾸면 09:00이 된다.
      await tapAndSettle(tester, find.text('AM'));
      await tapAndSettle(tester, find.text('OK'));
      expect(reminder.scheduled.last, const TimeOfDay(hour: 9, minute: 0));
      expect(reminder.scheduled, hasLength(2));
    });

    testWidgets('휴대폰이 아닌 플랫폼에서는 알림 설정을 보여 주지 않는다', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await pumpApp(tester);
        await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));
        expect(find.text('settings.reminder_section'), findsNothing);
        expect(find.text('settings.theme_section'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('백업 화면에 들어가고, 보드가 없으면 내보내기가 꺼진다', (tester) async {
      await pumpApp(tester);
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));
      await tapAndSettle(tester, find.text('settings.backup'));

      expect(find.byType(BackupScreen), findsOneWidget);
      SettingsRow rowOf(String label) => tester.widget<SettingsRow>(
            find.ancestor(of: find.text(label), matching: find.byType(SettingsRow)),
          );
      expect(rowOf('backup.save').onTap, isNull);
      expect(rowOf('backup.share').onTap, isNull);
      expect(rowOf('backup.import_merge').onTap, isNotNull);
      expect(rowOf('backup.import_replace').onTap, isNotNull);
    });

    testWidgets('보드가 있으면 내보내기를 누를 수 있다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await tapAndSettle(tester, find.byIcon(Icons.settings_rounded));
      await tapAndSettle(tester, find.text('settings.backup'));

      final save = tester.widget<SettingsRow>(
        find.ancestor(of: find.text('backup.save'), matching: find.byType(SettingsRow)),
      );
      expect(save.onTap, isNotNull);
    });
  });

  group('백업 provider', () {
    late ProviderContainer container;

    setUp(() {
      db = _FakeDb()..boards.add(_board());
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
    });

    tearDown(() => container.dispose());

    Future<MandalartBoardsNotifier> loaded() async {
      final notifier = container.read(mandalartBoardsProvider.notifier);
      await notifier.loadBoards();
      return notifier;
    }

    test('내보낸 JSON을 추가로 불러오면 보드가 늘고, 교체하면 파일 내용만 남는다', () async {
      final notifier = await loaded();
      final imported = decodeBackup(await notifier.exportJson());

      await notifier.importBoards(imported, replace: false);
      expect(container.read(mandalartBoardsProvider).value, hasLength(2));

      final current = container.read(currentBoardProvider.notifier);
      await current.loadBoard(container.read(mandalartBoardsProvider).value!.first.id!);
      expect(container.read(currentBoardProvider), isNotNull);

      await notifier.importBoards(imported, replace: true);
      // 열려 있던 보드는 지워졌으므로 비운다.
      expect(container.read(currentBoardProvider), isNull);
      final boards = container.read(mandalartBoardsProvider).value!;
      expect(boards, hasLength(1));
      expect(boards.single.centerGoal, 'Center');
      expect(boards.single.subGoals.first.title, 'Old');
    });
  });

  group('되돌리기', () {
    Future<void> deleteFromCard(WidgetTester tester) async {
      await tapAndSettle(tester, find.byIcon(Icons.more_vert_rounded));
      await tapAndSettle(tester, find.text('board.menu_delete'));
      await tapAndSettle(tester, find.text('board.delete_cta'));
    }

    Future<void> clearOldCell(WidgetTester tester) async {
      await tester.ensureVisible(find.text('cell.clear'));
      await tapAndSettle(tester, find.text('cell.clear'));
      await tapAndSettle(tester, find.text('cell.clear_cta'));
    }

    testWidgets('보드를 삭제한 뒤 되돌리기를 누르면 내용 그대로 돌아온다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await deleteFromCard(tester);
      expect(db.boards, isEmpty);

      await tapAndSettle(tester, find.text('common.undo'));
      expect(db.boards, hasLength(1));
      expect(find.text('Center'), findsOneWidget);
      expect(find.text('board.restored'), findsOneWidget);
      expect(savedGoal().title, 'Old');
      expect(savedGoal().description, 'Old memo');
    });

    testWidgets('보드 삭제 뒤 5초가 지나면 되돌리기 버튼이 사라진다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await deleteFromCard(tester);
      expect(find.text('common.undo'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('common.undo'), findsNothing);
      expect(db.boards, isEmpty);
    });

    testWidgets('칸 비우기 뒤 되돌리기를 누르면 제목, 메모, 진행률이 돌아온다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tapAndSettle(tester, find.text('Old'));
      await clearOldCell(tester);
      expect(savedGoal().title, '');

      await tapAndSettle(tester, find.text('common.undo'));
      expect(savedGoal().title, 'Old');
      expect(savedGoal().description, 'Old memo');
      expect(savedGoal().progress, 80);
      expect(find.text('cell.restored'), findsOneWidget);
    });

    testWidgets('입력 중 비우고 되돌려도 대기 중 저장이 칸을 다시 바꾸지 않는다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tapAndSettle(tester, find.text('Old'));
      await tester.enterText(sheetField(), 'Typing');
      await tester.pump();
      await clearOldCell(tester);

      await tapAndSettle(tester, find.text('common.undo'));
      await tester.pump(const Duration(seconds: 1));
      expect(savedGoal().title, 'Old');
      expect(savedGoal().description, 'Old memo');
      expect(savedGoal().progress, 80);
    });

    testWidgets('스크린 리더가 켜져 있으면 5초가 지나도 되돌리기 버튼이 남아 있다', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await pumpApp(tester, boards: [_board()]);
      await deleteFromCard(tester);

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('common.undo'), findsOneWidget);
    });

    testWidgets('보드 삭제에 실패하면 보던 화면이 남고 삭제했다고 알리지 않는다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      db.failWrite = true;

      await tapAndSettle(
        tester,
        find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.more_vert_rounded)),
      );
      await tapAndSettle(tester, find.text('board.menu_delete'));
      await tapAndSettle(tester, find.text('board.delete_cta'));

      expect(db.boards, hasLength(1));
      expect(find.text('board.share'), findsOneWidget);
      expect(find.text('board.deleted'), findsNothing);
      expect(find.text('common.error'), findsOneWidget);
    });

    testWidgets('칸 비우기에 실패하면 입력 중이던 제목은 그대로 저장된다', (tester) async {
      await pumpApp(tester, boards: [_board()]);
      await openBoard(tester);
      await tapAndSettle(tester, find.text('Old'));
      await tester.enterText(sheetField(), 'Typing');
      await tester.pump();
      db.failWrite = true;
      await clearOldCell(tester);
      db.failWrite = false;

      await tester.pump(const Duration(seconds: 1));
      expect(savedGoal().title, 'Typing');
      expect(find.text('cell.cleared'), findsNothing);
    });

    testWidgets('2단에서 보던 보드를 지우고 되돌리면 그 보드가 다시 열린다', (tester) async {
      await pumpApp(
        tester,
        boards: [_board(), _board(id: 2, title: 'Second')],
        width: 1000,
      );
      Finder detailText(String text) =>
          find.descendant(of: find.byType(BoardScreen), matching: find.text(text));
      expect(detailText('Center'), findsWidgets);

      await tapAndSettle(
        tester,
        find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.more_vert_rounded)),
      );
      await tapAndSettle(tester, find.text('board.menu_delete'));
      await tapAndSettle(tester, find.text('board.delete_cta'));
      // 지운 뒤에는 남은 첫 보드가 열린다.
      expect(detailText('Second'), findsWidgets);
      expect(detailText('Center'), findsNothing);

      await tapAndSettle(tester, find.text('common.undo'));
      expect(find.text('board.share'), findsOneWidget);
      expect(detailText('Center'), findsWidgets);
      expect(detailText('Second'), findsNothing);
      expect(find.text('board.restored'), findsOneWidget);
    });

    group('provider', () {
      late ProviderContainer container;

      setUp(() async {
        db = _FakeDb()..boards.add(_board());
        await db.addChecklistItem(10, 'A');
        container = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)],
        );
      });

      tearDown(() => container.dispose());

      test('deleteBoard가 돌려준 보드를 restoreBoard에 넣으면 같은 내용으로 돌아온다', () async {
        final boards = container.read(mandalartBoardsProvider.notifier);
        await boards.loadBoards();

        final snapshot = await boards.deleteBoard(1);
        expect(container.read(mandalartBoardsProvider).value, isEmpty);

        final id = await boards.restoreBoard(snapshot!);
        final restored = container.read(mandalartBoardsProvider).value!.single;
        expect(restored.id, id);
        expect(restored.centerGoal, 'Center');
        expect(restored.subGoals.first.title, 'Old');
        expect(restored.subGoals.first.checklistItems.single.title, 'A');
      });

      test('clearGoal이 돌려준 칸을 restoreGoal에 넣으면 비우기 전과 같다', () async {
        final current = container.read(currentBoardProvider.notifier);
        await current.loadBoard(1);
        final before = container.read(currentBoardProvider)!.subGoals.first;

        final snapshot = await current.clearGoal(before.id!);
        expect(container.read(currentBoardProvider)!.subGoals.first.title, '');

        await current.restoreGoal(snapshot!);
        final after = container.read(currentBoardProvider)!.subGoals.first;
        expect(after.title, before.title);
        expect(after.description, before.description);
        expect(after.progress, before.progress);
        expect(after.checklistItems.map((i) => (i.title, i.isDone)), [('A', false)]);
      });

      test('열린 보드가 닫힌 뒤에도 restoreGoal은 칸을 되돌린다', () async {
        final current = container.read(currentBoardProvider.notifier);
        await current.loadBoard(1);
        final snapshot = await current.clearGoal(10);
        current.clearBoard();

        await current.restoreGoal(snapshot!);
        expect(db.boards.first.subGoals.first.title, 'Old');
        expect(db.boards.first.subGoals.first.checklistItems.single.title, 'A');
      });
    });
  });

  group('펼친 폴더블', () {
    testWidgets('목록과 상세가 2단으로 보이고 첫 보드가 열린다', (tester) async {
      await pumpApp(
        tester,
        boards: [_board(), _board(id: 2, title: 'Second')],
        width: 1000,
      );

      expect(find.text('home.my_boards'), findsOneWidget);
      expect(find.text('board.share'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);

      await tapAndSettle(tester, find.text('Second').first);
      expect(find.text('Second'), findsWidgets);
      expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    });

    testWidgets('왼쪽 여백은 목록만 처리하고 상세 영역을 밀지 않는다', (tester) async {
      tester.view.padding = const FakeViewPadding(left: 60);
      addTearDown(tester.view.resetPadding);
      await pumpApp(tester, boards: [_board()], width: 1000);

      const paneLeft = 60 + 302.0;
      expect(tester.getTopLeft(find.byType(PrimaryButton)).dx, paneLeft + 16);
    });

    testWidgets('왼쪽 목록도 스크린리더에서 읽을 수 있다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, boards: [_board()], width: 1000);

      // 툴팁은 라벨이 아니라 tooltip으로 노출되므로 글자 요소로 확인한다.
      expect(find.bySemanticsLabel('home.my_boards'), findsOneWidget);
      expect(find.bySemanticsLabel('board.share'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('접고 펼쳐도 보던 보드가 유지된다', (tester) async {
      await pumpApp(tester, boards: [_board()], width: 1000);
      expect(find.text('board.share'), findsOneWidget);

      tester.view.physicalSize = const Size(500, 1600);
      await tester.pumpAndSettle();
      expect(find.text('board.share'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);

      tester.view.physicalSize = const Size(1000, 1600);
      await tester.pumpAndSettle();
      expect(find.text('home.my_boards'), findsOneWidget);
      expect(find.text('board.share'), findsOneWidget);
    });
  });
}
