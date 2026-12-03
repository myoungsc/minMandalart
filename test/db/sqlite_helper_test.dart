import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mandalart/core/db/sqlite_helper.dart';
import 'package:mandalart/core/providers/goal_provider.dart';
import 'package:mandalart/models/goal_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  // sqflite_ffi 초기화
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('SQLiteHelper MandalartBoard CRUD 테스트', () {
    late SQLiteHelper helper;

    setUp(() async {
      helper = SQLiteHelper.instance;
    });

    test('MandalartBoard 생성 테스트', () async {
      final now = DateTime.now();
      final board = MandalartBoard(
        centerGoal: '테스트 중앙 목표',
        description: '테스트 설명',
        createdAt: now,
      );

      final id = await helper.createMandalartBoard(board);

      expect(id, greaterThan(0));
    });

    test('MandalartBoard 읽기 테스트', () async {
      final now = DateTime.now();
      final board = MandalartBoard(
        centerGoal: '읽기 테스트 목표',
        description: '읽기 테스트 설명',
        createdAt: now,
      );

      final id = await helper.createMandalartBoard(board);
      final readBoard = await helper.readMandalartBoard(id);

      expect(readBoard, isNotNull);
      expect(readBoard?.centerGoal, '읽기 테스트 목표');
      expect(readBoard?.description, '읽기 테스트 설명');
    });

    test('존재하지 않는 MandalartBoard 읽기 테스트', () async {
      final readBoard = await helper.readMandalartBoard(99999);

      expect(readBoard, isNull);
    });

    test('모든 MandalartBoard 읽기 테스트', () async {
      final now = DateTime.now();

      // 여러 개의 보드 생성
      await helper.createMandalartBoard(MandalartBoard(
        centerGoal: '목표 1',
        createdAt: now,
      ));
      await helper.createMandalartBoard(MandalartBoard(
        centerGoal: '목표 2',
        createdAt: now.add(const Duration(seconds: 1)),
      ));
      await helper.createMandalartBoard(MandalartBoard(
        centerGoal: '목표 3',
        createdAt: now.add(const Duration(seconds: 2)),
      ));

      final boards = await helper.readAllMandalartBoards();

      expect(boards.length, greaterThanOrEqualTo(3));
      // 최신순 정렬 확인 (created_at DESC)
      expect(boards.first.centerGoal, '목표 3');
    });

    test('MandalartBoard 업데이트 테스트', () async {
      final now = DateTime.now();
      final board = MandalartBoard(
        centerGoal: '원본 목표',
        description: '원본 설명',
        createdAt: now,
      );

      final id = await helper.createMandalartBoard(board);
      final readBoard = await helper.readMandalartBoard(id);

      final updatedBoard = readBoard!.copyWith(
        centerGoal: '수정된 목표',
        description: '수정된 설명',
        updatedAt: DateTime.now(),
      );

      final updateCount = await helper.updateMandalartBoard(updatedBoard);
      final finalBoard = await helper.readMandalartBoard(id);

      expect(updateCount, 1);
      expect(finalBoard?.centerGoal, '수정된 목표');
      expect(finalBoard?.description, '수정된 설명');
    });

    test('MandalartBoard 삭제 테스트', () async {
      final now = DateTime.now();
      final board = MandalartBoard(
        centerGoal: '삭제할 목표',
        createdAt: now,
      );

      final id = await helper.createMandalartBoard(board);
      expect(await helper.readMandalartBoard(id), isNotNull);

      final deleteCount = await helper.deleteMandalartBoard(id);
      final deletedBoard = await helper.readMandalartBoard(id);

      expect(deleteCount, 1);
      expect(deletedBoard, isNull);
    });
  });

  group('SQLiteHelper Goal CRUD 테스트', () {
    late SQLiteHelper helper;
    late int boardId;

    setUp(() async {
      helper = SQLiteHelper.instance;

      // 테스트용 보드 생성
      final board = MandalartBoard(
        centerGoal: '테스트 보드',
        createdAt: DateTime.now(),
      );
      boardId = await helper.createMandalartBoard(board);
    });

    test('Goal 생성 테스트', () async {
      final now = DateTime.now();
      final goal = Goal(
        title: '테스트 목표',
        description: '테스트 설명',
        parentId: boardId,
        position: 0,
        progress: 0,
        createdAt: now,
      );

      final id = await helper.createGoal(goal);

      expect(id, greaterThan(0));
    });

    test('Goal 읽기 테스트', () async {
      final now = DateTime.now();
      final goal = Goal(
        title: '읽기 테스트',
        description: '읽기 설명',
        parentId: boardId,
        position: 1,
        progress: 50,
        createdAt: now,
      );

      final id = await helper.createGoal(goal);
      final readGoal = await helper.readGoal(id);

      expect(readGoal, isNotNull);
      expect(readGoal?.title, '읽기 테스트');
      expect(readGoal?.description, '읽기 설명');
      expect(readGoal?.position, 1);
      expect(readGoal?.progress, 50);
    });

    test('존재하지 않는 Goal 읽기 테스트', () async {
      final readGoal = await helper.readGoal(99999);

      expect(readGoal, isNull);
    });

    test('boardId로 Goal 목록 읽기 테스트', () async {
      final now = DateTime.now();

      // 여러 개의 목표 생성
      await helper.createGoal(Goal(
        title: '목표 1',
        parentId: boardId,
        position: 2,
        createdAt: now,
      ));
      await helper.createGoal(Goal(
        title: '목표 2',
        parentId: boardId,
        position: 0,
        createdAt: now,
      ));
      await helper.createGoal(Goal(
        title: '목표 3',
        parentId: boardId,
        position: 1,
        createdAt: now,
      ));

      final goals = await helper.readGoalsByBoardId(boardId);

      expect(goals.length, 3);
      // position으로 정렬되어야 함
      expect(goals[0].position, 0);
      expect(goals[1].position, 1);
      expect(goals[2].position, 2);
      expect(goals[0].title, '목표 2');
      expect(goals[1].title, '목표 3');
      expect(goals[2].title, '목표 1');
    });

    test('Goal 업데이트 테스트', () async {
      final now = DateTime.now();
      final goal = Goal(
        title: '원본 제목',
        description: '원본 설명',
        parentId: boardId,
        position: 0,
        progress: 0,
        createdAt: now,
      );

      final id = await helper.createGoal(goal);
      final readGoal = await helper.readGoal(id);

      final updatedGoal = readGoal!.copyWith(
        title: '수정된 제목',
        description: '수정된 설명',
        progress: 75,
        updatedAt: DateTime.now(),
      );

      final updateCount = await helper.updateGoal(updatedGoal);
      final finalGoal = await helper.readGoal(id);

      expect(updateCount, 1);
      expect(finalGoal?.title, '수정된 제목');
      expect(finalGoal?.description, '수정된 설명');
      expect(finalGoal?.progress, 75);
    });

    test('Goal 삭제 테스트', () async {
      final now = DateTime.now();
      final goal = Goal(
        title: '삭제할 목표',
        parentId: boardId,
        position: 0,
        createdAt: now,
      );

      final id = await helper.createGoal(goal);
      expect(await helper.readGoal(id), isNotNull);

      final deleteCount = await helper.deleteGoal(id);
      final deletedGoal = await helper.readGoal(id);

      expect(deleteCount, 1);
      expect(deletedGoal, isNull);
    });

    test('MandalartBoard 삭제 테스트 with Goals', () async {
      final now = DateTime.now();

      // Goal 생성
      final goal1 = Goal(
        title: 'Cascade 테스트 1',
        parentId: boardId,
        position: 0,
        createdAt: now,
      );
      final goal2 = Goal(
        title: 'Cascade 테스트 2',
        parentId: boardId,
        position: 1,
        createdAt: now,
      );

      await helper.createGoal(goal1);
      await helper.createGoal(goal2);

      final goalsBefore = await helper.readGoalsByBoardId(boardId);
      expect(goalsBefore.length, 2);

      // Board 삭제
      final deleteCount = await helper.deleteMandalartBoard(boardId);
      expect(deleteCount, 1);

      // Board가 삭제되었는지 확인
      final deletedBoard = await helper.readMandalartBoard(boardId);
      expect(deletedBoard, isNull);

      // 하위 Goal도 함께 삭제되었는지 확인
      expect(await helper.readGoalsByBoardId(boardId), isEmpty);
    });
  });

  group('SQLiteHelper 통합 테스트', () {
    late SQLiteHelper helper;

    setUp(() async {
      helper = SQLiteHelper.instance;
    });

    test('MandalartBoard와 Goal을 함께 생성하고 조회 테스트', () async {
      final now = DateTime.now();

      // Board 생성
      final board = MandalartBoard(
        centerGoal: '통합 테스트 목표',
        description: '통합 테스트 설명',
        createdAt: now,
      );
      final boardId = await helper.createMandalartBoard(board);

      // Goal 8개 생성 (만다라트는 8개의 세부 목표)
      for (int i = 0; i < 8; i++) {
        await helper.createGoal(Goal(
          title: '세부 목표 $i',
          parentId: boardId,
          position: i,
          progress: i * 10,
          createdAt: now,
        ));
      }

      // Board와 Goal 함께 조회
      final readBoard = await helper.readMandalartBoard(boardId);

      expect(readBoard, isNotNull);
      expect(readBoard?.centerGoal, '통합 테스트 목표');
      expect(readBoard?.subGoals.length, 8);
      expect(readBoard?.subGoals[0].title, '세부 목표 0');
      expect(readBoard?.subGoals[7].title, '세부 목표 7');

      // overallProgress 계산 테스트
      // (0 + 10 + 20 + 30 + 40 + 50 + 60 + 70) / 8 = 280 / 8 = 35
      expect(readBoard?.overallProgress, 35);
    });
  });

  group('보드 생성과 마이그레이션', () {
    test('createBoardWithEmptyGoals는 빈 칸 8개를 함께 만든다', () async {
      final helper = SQLiteHelper.instance;
      final id = await helper.createBoardWithEmptyGoals(
        MandalartBoard(centerGoal: '트랜잭션', createdAt: DateTime.now()),
      );

      final goals = await helper.readGoalsByBoardId(id);
      expect(goals.map((g) => g.position), [0, 1, 2, 3, 4, 5, 6, 7]);
      expect(goals.every((g) => g.title.isEmpty), isTrue);
    });

    test('migrateToV2는 고아, 중복을 지우고 빠진 칸을 채운다', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(db.close);
      await db.execute(
        'CREATE TABLE mandalart_boards (id INTEGER PRIMARY KEY AUTOINCREMENT, center_goal TEXT NOT NULL, description TEXT, created_at TEXT NOT NULL, updated_at TEXT)',
      );
      await db.execute(
        'CREATE TABLE goals (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, description TEXT, parent_id INTEGER NOT NULL, position INTEGER NOT NULL, is_completed INTEGER NOT NULL, progress INTEGER NOT NULL, created_at TEXT NOT NULL, updated_at TEXT)',
      );
      await db.insert('mandalart_boards', {
        'id': 1,
        'center_goal': '보드',
        'created_at': '2026-01-01T00:00:00.000',
      });
      Future<void> addGoal(String title, int parentId, int position) =>
          db.insert('goals', {
            'title': title,
            'parent_id': parentId,
            'position': position,
            'is_completed': 0,
            'progress': 0,
            'created_at': '2026-01-01T00:00:00.000',
          });
      await addGoal('고아', 99, 0);
      await addGoal('예전 중복', 1, 3);
      await addGoal('최신', 1, 3);

      await SQLiteHelper.migrateToV2(db);

      final rows = await db.query('goals', orderBy: 'position');
      expect(rows.map((r) => r['parent_id']).toSet(), {1});
      expect(rows.map((r) => r['position']), [0, 1, 2, 3, 4, 5, 6, 7]);
      expect(rows.map((r) => r['title']).where((t) => t != ''), ['최신']);
    });
  });

  group('체크리스트', () {
    final helper = SQLiteHelper.instance;
    late int boardId;
    late Goal goal;

    Future<Goal> reload() async {
      final board = await helper.readMandalartBoard(boardId);
      return board!.subGoals.firstWhere((g) => g.id == goal.id);
    }

    setUp(() async {
      boardId = await helper.createBoardWithEmptyGoals(
        MandalartBoard(centerGoal: '체크리스트', createdAt: DateTime.now()),
      );
      goal = (await helper.readMandalartBoard(boardId))!.subGoals.first;
    });

    test('항목은 추가한 순서로 읽고, 다른 칸과 섞이지 않는다', () async {
      await helper.addChecklistItem(goal.id!, '첫째');
      await helper.addChecklistItem(goal.id!, '둘째');

      final board = await helper.readMandalartBoard(boardId);
      expect(board!.subGoals[0].checklistItems.map((i) => i.title), ['첫째', '둘째']);
      expect(board.subGoals[0].checklistItems.map((i) => i.position), [0, 1]);
      expect(board.subGoals[1].checklistItems, isEmpty);
    });

    test('진행률은 완료 항목 비율로 계산되고, 항목이 없어지면 0이 된다', () async {
      await helper.addChecklistItem(goal.id!, 'A');
      await helper.addChecklistItem(goal.id!, 'B');
      await helper.addChecklistItem(goal.id!, 'C');
      expect((await reload()).progress, 0);

      var items = (await reload()).checklistItems;
      await helper.setChecklistItemDone(items[0], true);
      expect((await reload()).progress, 33);

      await helper.setChecklistItemDone(items[1], true);
      await helper.setChecklistItemDone(items[2], true);
      expect((await reload()).progress, 100);

      await helper.setChecklistItemDone(items[2], false);
      expect((await reload()).progress, 66);

      await helper.deleteChecklistItem(items[2]);
      expect((await reload()).progress, 100);

      for (final item in (await reload()).checklistItems) {
        await helper.deleteChecklistItem(item);
      }
      expect((await reload()).progress, 0);
    });

    test('완료 토글은 체크리스트가 없는 칸에만 적용된다', () async {
      await helper.setGoalCompleted(goal.id!, true);
      expect((await reload()).progress, 100);
      await helper.setGoalCompleted(goal.id!, false);
      expect((await reload()).progress, 0);

      await helper.addChecklistItem(goal.id!, 'A');
      await helper.setGoalCompleted(goal.id!, true);
      expect((await reload()).progress, 0);
    });

    test('항목을 처음 추가하면 기존 수동 진행률을 대체한다', () async {
      await helper.updateGoal(goal.copyWith(title: '기존', progress: 40));
      expect((await reload()).progress, 40);

      await helper.addChecklistItem(goal.id!, 'A');
      expect((await reload()).progress, 0);
    });

    test('칸 비우기는 내용과 체크리스트를 함께 지운다', () async {
      await helper.updateGoal(
        goal.copyWith(title: '제목', description: '설명', progress: 100),
      );
      await helper.addChecklistItem(goal.id!, 'A');

      await helper.clearGoal(goal.id!);

      final cleared = await reload();
      expect(cleared.title, '');
      expect(cleared.description, isNull);
      expect(cleared.progress, 0);
      expect(cleared.checklistItems, isEmpty);
    });

    test('마감일은 날짜만 저장되고, 지우기와 칸 비우기로 없어진다', () async {
      await helper.setGoalDueDate(goal.id!, DateTime(2026, 12, 25, 13, 30));
      expect((await reload()).dueDate, DateTime(2026, 12, 25));

      await helper.setGoalDueDate(goal.id!, null);
      expect((await reload()).dueDate, isNull);

      await helper.setGoalDueDate(goal.id!, DateTime(2026, 12, 25));
      await helper.clearGoal(goal.id!);
      expect((await reload()).dueDate, isNull);
    });

    test('완료 토글: 처음 완료한 시각을 남기고, 다시 완료해도 유지하며, 풀면 지운다', () async {
      await helper.setGoalCompleted(goal.id!, true);
      final first = (await reload()).completedAt;
      expect(first, isNotNull);

      await helper.setGoalCompleted(goal.id!, true);
      expect((await reload()).completedAt, first);

      await helper.setGoalCompleted(goal.id!, false);
      expect((await reload()).completedAt, isNull);
    });

    test('체크리스트: 항목마다 완료 시각을 남기고, 칸은 100%가 될 때 남는다', () async {
      await helper.addChecklistItem(goal.id!, 'A');
      await helper.addChecklistItem(goal.id!, 'B');
      var items = (await reload()).checklistItems;

      await helper.setChecklistItemDone(items[0], true);
      var current = await reload();
      expect(current.checklistItems.map((i) => i.completedAt != null), [true, false]);
      expect(current.completedAt, isNull);

      await helper.setChecklistItemDone(items[1], true);
      current = await reload();
      expect(current.completedAt, isNotNull);
      final firstAt = current.checklistItems[0].completedAt;

      await helper.setChecklistItemDone(items[1], false);
      current = await reload();
      expect(current.completedAt, isNull);
      expect(current.checklistItems[1].completedAt, isNull);
      expect(current.checklistItems[0].completedAt, firstAt);
    });

    test('완료 시각이 없던 옛 완료 칸에 다시 완료를 써도 시각을 지어내지 않는다', () async {
      await (await helper.database)
          .update('goals', {'progress': 100}, where: 'id = ?', whereArgs: [goal.id]);

      await helper.setGoalCompleted(goal.id!, true);

      expect((await reload()).completedAt, isNull);
    });

    test('칸 비우기는 완료 시각도 지운다', () async {
      await helper.setGoalCompleted(goal.id!, true);
      await helper.clearGoal(goal.id!);
      expect((await reload()).completedAt, isNull);
    });

    test('countCompletedSince: 항목은 항목 수만큼, 체크리스트 없는 칸은 하나로 센다', () async {
      final from = DateTime.now().subtract(const Duration(minutes: 1));
      final before = await helper.countCompletedSince(from);

      await helper.setGoalCompleted(goal.id!, true);
      expect(await helper.countCompletedSince(from), before + 1);

      final other = (await helper.readMandalartBoard(boardId))!.subGoals[1];
      await helper.addChecklistItem(other.id!, 'A');
      await helper.addChecklistItem(other.id!, 'B');
      final board = (await helper.readMandalartBoard(boardId))!;
      for (final item in board.subGoals[1].checklistItems) {
        await helper.setChecklistItemDone(item, true);
      }
      expect(await helper.countCompletedSince(from), before + 3);

      final later = DateTime.now().add(const Duration(minutes: 1));
      expect(await helper.countCompletedSince(later), 0);

      // 지금보다 뒤의 시각은 세지 않는다.
      await (await helper.database).update(
        'goals',
        {'completed_at': DateTime.now().add(const Duration(days: 30)).toIso8601String()},
        where: 'id = ?',
        whereArgs: [goal.id],
      );
      expect(await helper.countCompletedSince(from), before + 2);
    });

    test('v3 DB를 v4로 올리면 기존 목표가 유지되고 마감일을 쓸 수 있다', () async {
      final dir = await Directory.systemTemp.createTemp('mandalart');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/upgrade.db';

      final v3 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE mandalart_boards (id INTEGER PRIMARY KEY AUTOINCREMENT, center_goal TEXT NOT NULL, description TEXT, created_at TEXT NOT NULL, updated_at TEXT)',
            );
            await db.execute(
              'CREATE TABLE goals (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, description TEXT, parent_id INTEGER NOT NULL, position INTEGER NOT NULL, is_completed INTEGER NOT NULL, progress INTEGER NOT NULL, created_at TEXT NOT NULL, updated_at TEXT, FOREIGN KEY (parent_id) REFERENCES mandalart_boards (id) ON DELETE CASCADE)',
            );
            await db.execute(
              'CREATE TABLE checklist_items (id INTEGER PRIMARY KEY AUTOINCREMENT, goal_id INTEGER NOT NULL, title TEXT NOT NULL, is_done INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL, created_at TEXT NOT NULL, FOREIGN KEY (goal_id) REFERENCES goals (id) ON DELETE CASCADE)',
            );
            await db.insert('mandalart_boards', {
              'id': 1,
              'center_goal': '보드',
              'created_at': '2026-01-01T00:00:00.000',
            });
            await db.insert('goals', {
              'id': 1,
              'title': '기존 목표',
              'parent_id': 1,
              'position': 0,
              'is_completed': 0,
              'progress': 40,
              'created_at': '2026-01-01T00:00:00.000',
            });
            await db.insert('checklist_items', {
              'goal_id': 1,
              'title': '기존 항목',
              'position': 0,
              'created_at': '2026-01-01T00:00:00.000',
            });
          },
        ),
      );
      await v3.close();

      final v4 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 4, onUpgrade: SQLiteHelper.upgrade),
      );
      addTearDown(v4.close);

      expect(await v4.getVersion(), 4);
      final goal = Goal.fromMap((await v4.query('goals')).single);
      expect(goal.title, '기존 목표');
      expect(goal.progress, 40);
      expect(goal.dueDate, isNull);
      expect((await v4.query('checklist_items')).single['title'], '기존 항목');

      await v4.update('goals', {'due_date': '2026-12-25T00:00:00.000'});
      expect(Goal.fromMap((await v4.query('goals')).single).dueDate, DateTime(2026, 12, 25));
    });

    test('v4 DB를 v5로 올리면 기존 데이터가 유지되고 완료 시각을 쓸 수 있다', () async {
      final dir = await Directory.systemTemp.createTemp('mandalart');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/upgrade.db';

      // _createDB는 v5 스키마를 만들므로 v4 스키마를 직접 쓴다.
      final v4 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE mandalart_boards (id INTEGER PRIMARY KEY AUTOINCREMENT, center_goal TEXT NOT NULL, description TEXT, created_at TEXT NOT NULL, updated_at TEXT)',
            );
            await db.execute(
              'CREATE TABLE goals (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, description TEXT, parent_id INTEGER NOT NULL, position INTEGER NOT NULL, is_completed INTEGER NOT NULL, progress INTEGER NOT NULL, created_at TEXT NOT NULL, updated_at TEXT, due_date TEXT, FOREIGN KEY (parent_id) REFERENCES mandalart_boards (id) ON DELETE CASCADE)',
            );
            await db.execute(
              'CREATE TABLE checklist_items (id INTEGER PRIMARY KEY AUTOINCREMENT, goal_id INTEGER NOT NULL, title TEXT NOT NULL, is_done INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL, created_at TEXT NOT NULL, FOREIGN KEY (goal_id) REFERENCES goals (id) ON DELETE CASCADE)',
            );
            await db.insert('mandalart_boards', {
              'id': 1,
              'center_goal': '보드',
              'created_at': '2026-01-01T00:00:00.000',
            });
            await db.insert('goals', {
              'id': 1,
              'title': '완료한 목표',
              'parent_id': 1,
              'position': 0,
              'is_completed': 0,
              'progress': 100,
              'created_at': '2026-01-01T00:00:00.000',
            });
            await db.insert('checklist_items', {
              'goal_id': 1,
              'title': '완료한 항목',
              'is_done': 1,
              'position': 0,
              'created_at': '2026-01-01T00:00:00.000',
            });
          },
        ),
      );
      await v4.close();

      final v5 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 5, onUpgrade: SQLiteHelper.upgrade),
      );
      addTearDown(v5.close);

      expect(await v5.getVersion(), 5);
      final goal = Goal.fromMap((await v5.query('goals')).single);
      expect(goal.title, '완료한 목표');
      expect(goal.progress, 100);
      expect(goal.completedAt, isNull);
      final item = ChecklistItem.fromMap((await v5.query('checklist_items')).single);
      expect(item.isDone, isTrue);
      expect(item.completedAt, isNull);

      const at = '2026-12-03T10:00:00.000';
      await v5.update('goals', {'completed_at': at});
      await v5.update('checklist_items', {'completed_at': at});
      expect(Goal.fromMap((await v5.query('goals')).single).completedAt, DateTime.parse(at));
      expect(
        ChecklistItem.fromMap((await v5.query('checklist_items')).single).completedAt,
        DateTime.parse(at),
      );
    });

    test('보드를 삭제하면 항목도 함께 삭제된다', () async {
      final itemId = await helper.addChecklistItem(goal.id!, 'A');

      await helper.deleteMandalartBoard(boardId);

      final db = await helper.database;
      expect(
        await db.query('checklist_items', where: 'id = ?', whereArgs: [itemId]),
        isEmpty,
      );
    });

    test('Notifier는 저장 후 현재 보드와 홈 목록을 함께 갱신한다', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(currentBoardProvider.notifier);
      await notifier.loadBoard(boardId);
      final boards = container.read(mandalartBoardsProvider.notifier);
      await boards.loadBoards();

      await notifier.setGoalCompleted(goal.id!, true);
      await notifier.addChecklistItem(goal.id!, 'A');
      var current = container.read(currentBoardProvider)!.subGoals.first;
      expect(current.checklistItems.single.title, 'A');
      expect(current.progress, 0);

      await notifier.setChecklistItemDone(current.checklistItems.single, true);
      final listed = container
          .read(mandalartBoardsProvider)
          .requireValue
          .firstWhere((b) => b.id == boardId);
      expect(listed.subGoals.first.progress, 100);
    });

    test('칸을 비운 뒤 restoreGoal로 되돌리면 비우기 전과 같다', () async {
      await helper.updateGoalText(goal.id!, '제목', '메모');
      await helper.setGoalDueDate(goal.id!, DateTime(2026, 12, 25));
      await helper.addChecklistItem(goal.id!, 'A');
      await helper.addChecklistItem(goal.id!, 'B');
      await helper.setChecklistItemDone((await reload()).checklistItems.first, true);
      final snapshot = await reload();
      expect(snapshot.progress, 50);

      await helper.clearGoal(goal.id!);
      await helper.restoreGoal(snapshot);

      final restored = await reload();
      expect(restored.title, '제목');
      expect(restored.description, '메모');
      expect(restored.progress, 50);
      expect(restored.dueDate, DateTime(2026, 12, 25));
      expect(restored.updatedAt, snapshot.updatedAt);
      expect(restored.checklistItems.map((i) => (i.title, i.isDone, i.position)), [
        ('A', true, 0),
        ('B', false, 1),
      ]);
    });

    test('완료한 칸을 비운 뒤 되돌리면 칸과 항목의 완료 시각이 비우기 전 값 그대로다', () async {
      await helper.updateGoalText(goal.id!, '제목', null);
      await helper.addChecklistItem(goal.id!, 'A');
      await helper.setChecklistItemDone((await reload()).checklistItems.single, true);
      final snapshot = await reload();
      expect(snapshot.completedAt, isNotNull);
      expect(snapshot.checklistItems.single.completedAt, isNotNull);

      await helper.clearGoal(goal.id!);
      expect((await reload()).completedAt, isNull);
      await helper.restoreGoal(snapshot);

      final restored = await reload();
      expect(restored.completedAt, snapshot.completedAt);
      expect(restored.checklistItems.single.completedAt, snapshot.checklistItems.single.completedAt);
    });

    test('되돌리기 전에 새로 넣은 항목은 남지 않는다', () async {
      await helper.updateGoalText(goal.id!, '제목', null);
      await helper.addChecklistItem(goal.id!, 'A');
      final snapshot = await reload();

      await helper.clearGoal(goal.id!);
      await helper.addChecklistItem(goal.id!, '새 항목');
      await helper.restoreGoal(snapshot);

      expect((await reload()).checklistItems.map((i) => i.title), ['A']);
    });

    test('deleteBoard가 돌려준 보드를 restoreBoard에 넣으면 새 id로 같은 내용이 생긴다', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await helper.updateGoalText(goal.id!, '제목', null);
      await helper.addChecklistItem(goal.id!, 'A');
      final boards = container.read(mandalartBoardsProvider.notifier);

      final snapshot = await boards.deleteBoard(boardId);
      expect(await helper.readMandalartBoard(boardId), isNull);

      final newId = await boards.restoreBoard(snapshot!);
      expect(newId, isNot(boardId));
      final restored = (await helper.readMandalartBoard(newId!))!;
      expect(restored.subGoals, hasLength(8));
      expect(restored.subGoals.first.title, '제목');
      expect(restored.subGoals.first.checklistItems.single.title, 'A');
    });

    test('v1 DB를 v3로 올리면 기존 목표가 유지되고 체크리스트를 쓸 수 있다', () async {
      final dir = await Directory.systemTemp.createTemp('mandalart');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/upgrade.db';

      final v1 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE mandalart_boards (id INTEGER PRIMARY KEY AUTOINCREMENT, center_goal TEXT NOT NULL, description TEXT, created_at TEXT NOT NULL, updated_at TEXT)',
            );
            await db.execute(
              'CREATE TABLE goals (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, description TEXT, parent_id INTEGER NOT NULL, position INTEGER NOT NULL, is_completed INTEGER NOT NULL, progress INTEGER NOT NULL, created_at TEXT NOT NULL, updated_at TEXT, FOREIGN KEY (parent_id) REFERENCES mandalart_boards (id) ON DELETE CASCADE)',
            );
            await db.insert('mandalart_boards', {
              'id': 1,
              'center_goal': '보드',
              'created_at': '2026-01-01T00:00:00.000',
            });
            await db.insert('goals', {
              'title': '기존 목표',
              'parent_id': 1,
              'position': 0,
              'is_completed': 0,
              'progress': 40,
              'created_at': '2026-01-01T00:00:00.000',
            });
          },
        ),
      );
      await v1.close();

      final v3 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 3, onUpgrade: SQLiteHelper.upgrade),
      );
      addTearDown(v3.close);

      expect(await v3.getVersion(), 3);
      final goals = await v3.query('goals', orderBy: 'position');
      expect(goals.length, 8);
      expect(goals.first['title'], '기존 목표');
      expect(goals.first['progress'], 40);
      expect(await v3.query('checklist_items'), isEmpty);
    });

    // v3 단계에서 만든 checklist_items에 v5의 ALTER가 중복 컬럼으로 실패하지 않는지 확인한다.
    test('v1 DB를 v5로 올려도 열린다', () async {
      final dir = await Directory.systemTemp.createTemp('mandalart');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/upgrade.db';

      final v1 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE mandalart_boards (id INTEGER PRIMARY KEY AUTOINCREMENT, center_goal TEXT NOT NULL, description TEXT, created_at TEXT NOT NULL, updated_at TEXT)',
            );
            await db.execute(
              'CREATE TABLE goals (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, description TEXT, parent_id INTEGER NOT NULL, position INTEGER NOT NULL, is_completed INTEGER NOT NULL, progress INTEGER NOT NULL, created_at TEXT NOT NULL, updated_at TEXT, FOREIGN KEY (parent_id) REFERENCES mandalart_boards (id) ON DELETE CASCADE)',
            );
          },
        ),
      );
      await v1.close();

      final v5 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 5, onUpgrade: SQLiteHelper.upgrade),
      );
      addTearDown(v5.close);

      expect(await v5.getVersion(), 5);
      final columns = await v5.rawQuery('PRAGMA table_info(checklist_items)');
      expect(columns.map((c) => c['name']), contains('completed_at'));
    });
  });

  // 싱글톤 DB를 다른 테스트와 함께 쓴다. 교체는 전부 지우므로 이 그룹은 파일 맨 끝에 둔다.
  group('백업 불러오기 (importBoards)', () {
    final helper = SQLiteHelper.instance;
    final created = DateTime(2025, 5, 6);
    final updated = DateTime(2025, 6, 7);

    MandalartBoard backupBoard(String title) => MandalartBoard(
          id: 999,
          centerGoal: title,
          createdAt: created,
          subGoals: [
            for (int p = 0; p < 8; p++)
              Goal(
                id: 9990 + p,
                title: p == 0 ? '체크리스트 칸' : (p == 1 ? '완료 칸' : ''),
                parentId: 999,
                position: p,
                // 체크리스트와 어긋난 진행률: 불러올 때 다시 계산돼야 한다.
                progress: p == 0 ? 90 : (p == 1 ? 100 : 0),
                createdAt: created,
                updatedAt: p == 0 ? updated : null,
                checklistItems: p == 0
                    ? [
                        ChecklistItem(id: 1, goalId: 9990, title: 'a', isDone: true, position: 0, createdAt: created),
                        ChecklistItem(id: 2, goalId: 9990, title: 'b', position: 1, createdAt: created),
                        ChecklistItem(id: 3, goalId: 9990, title: 'c', position: 2, createdAt: created),
                      ]
                    : const [],
              ),
          ],
        );

    test('추가: 기존 보드는 유지되고 새 id로 들어간다', () async {
      final existingId = await helper.createBoardWithEmptyGoals(
        MandalartBoard(centerGoal: '기존 보드', createdAt: DateTime.now()),
      );

      final ids = await helper.importBoards([backupBoard('가져온 보드')], replace: false);

      expect(ids, hasLength(1));
      expect(ids.single, isNot(999));
      expect(await helper.readMandalartBoard(existingId), isNotNull);
      final board = (await helper.readMandalartBoard(ids.single))!;
      expect(board.centerGoal, '가져온 보드');
      expect(board.subGoals, hasLength(8));
      expect(board.subGoals.every((g) => g.parentId == ids.single), isTrue);
    });

    test('체크리스트는 새 칸을 가리키고, 진행률은 다시 계산되며 수정 시각은 파일 값 그대로다', () async {
      final ids = await helper.importBoards([backupBoard('진행률')], replace: false);
      final board = (await helper.readMandalartBoard(ids.single))!;
      final goal = board.subGoals[0];

      expect(goal.id, isNot(9990));
      expect(goal.checklistItems.map((i) => i.title), ['a', 'b', 'c']);
      expect(goal.checklistItems.every((i) => i.goalId == goal.id), isTrue);
      expect(goal.progress, 33);
      expect(goal.updatedAt, updated);
      expect(board.subGoals[1].progress, 100, reason: '체크리스트 없는 칸은 파일 값');
    });

    test('완료 시각은 완료인 칸과 항목만 남기고, 아니면 지운다', () async {
      final at = DateTime(2025, 6, 1, 12);
      final board = backupBoard('완료 시각');
      final goals = board.subGoals;
      final fileBoard = board.copyWith(
        subGoals: [
          goals[0].copyWith(
            checklistItems: [
              ChecklistItem(id: 1, goalId: 9990, title: 'a', isDone: true, position: 0, createdAt: created, completedAt: at),
              ChecklistItem(id: 2, goalId: 9990, title: 'b', position: 1, createdAt: created, completedAt: at),
            ],
          ),
          goals[1].copyWith(completedAt: at),
          goals[2].copyWith(title: '진행 칸', progress: 40, completedAt: at),
          ...goals.skip(3),
        ],
      );

      final ids = await helper.importBoards([fileBoard], replace: false);
      final saved = (await helper.readMandalartBoard(ids.single))!.subGoals;

      expect(saved[1].completedAt, at);
      expect(saved[2].completedAt, isNull);
      expect(saved[0].checklistItems.map((i) => i.completedAt), [at, null]);
    });

    test('교체: 기존 보드를 모두 지우고 파일 보드만 남는다', () async {
      await helper.createBoardWithEmptyGoals(
        MandalartBoard(centerGoal: '지워질 보드', createdAt: DateTime.now()),
      );

      final ids = await helper.importBoards(
        [backupBoard('첫째'), backupBoard('둘째')],
        replace: true,
      );

      final boards = await helper.readAllBoardsFull();
      expect(boards.map((b) => b.id).toSet(), ids.toSet());
      expect(boards.map((b) => b.centerGoal).toSet(), {'첫째', '둘째'});
      expect(boards.first.subGoals[0].checklistItems, hasLength(3));
      final db = await helper.database;
      final orphans = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM goals WHERE parent_id NOT IN (SELECT id FROM mandalart_boards)',
      );
      expect(orphans.single['n'], 0);
    });
  });
}
