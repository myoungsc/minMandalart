import 'package:flutter_test/flutter_test.dart';
import 'package:mandalart/models/goal_model.dart';

void main() {
  group('Goal 모델 테스트', () {
    test('Goal 객체 생성 테스트', () {
      final now = DateTime.now();
      final goal = Goal(
        id: 1,
        title: '테스트 목표',
        description: '테스트 설명',
        parentId: 1,
        position: 0,
        isCompleted: false,
        progress: 50,
        createdAt: now,
      );

      expect(goal.id, 1);
      expect(goal.title, '테스트 목표');
      expect(goal.description, '테스트 설명');
      expect(goal.parentId, 1);
      expect(goal.position, 0);
      expect(goal.isCompleted, false);
      expect(goal.progress, 50);
      expect(goal.createdAt, now);
    });

    test('Goal toMap 변환 테스트', () {
      final now = DateTime.now();
      final goal = Goal(
        id: 1,
        title: '테스트 목표',
        description: '테스트 설명',
        parentId: 1,
        position: 0,
        isCompleted: true,
        progress: 75,
        createdAt: now,
        updatedAt: now,
      );

      final map = goal.toMap();

      expect(map['id'], 1);
      expect(map['title'], '테스트 목표');
      expect(map['description'], '테스트 설명');
      expect(map['parent_id'], 1);
      expect(map['position'], 0);
      expect(map['is_completed'], 1);
      expect(map['progress'], 75);
      expect(map['created_at'], now.toIso8601String());
      expect(map['updated_at'], now.toIso8601String());
    });

    test('Goal fromMap 변환 테스트', () {
      final now = DateTime.now();
      final map = {
        'id': 1,
        'title': '테스트 목표',
        'description': '테스트 설명',
        'parent_id': 1,
        'position': 0,
        'is_completed': 1,
        'progress': 75,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      };

      final goal = Goal.fromMap(map);

      expect(goal.id, 1);
      expect(goal.title, '테스트 목표');
      expect(goal.description, '테스트 설명');
      expect(goal.parentId, 1);
      expect(goal.position, 0);
      expect(goal.isCompleted, true);
      expect(goal.progress, 75);
    });

    test('Goal copyWith 테스트', () {
      final now = DateTime.now();
      final goal = Goal(
        id: 1,
        title: '테스트 목표',
        description: '테스트 설명',
        parentId: 1,
        position: 0,
        progress: 50,
        createdAt: now,
      );

      final updatedGoal = goal.copyWith(title: '수정된 목표', progress: 100);

      expect(updatedGoal.title, '수정된 목표');
      expect(updatedGoal.progress, 100);
      expect(updatedGoal.id, 1);
      expect(updatedGoal.description, '테스트 설명');
    });

    test('마감일은 직렬화 왕복되고, 키가 없는 map도 읽힌다', () {
      final goal = Goal(
        title: '목표',
        parentId: 1,
        position: 0,
        createdAt: DateTime(2026),
        dueDate: DateTime(2026, 12, 25),
      );
      final map = goal.toMap();
      expect(Goal.fromMap(map).dueDate, DateTime(2026, 12, 25));
      expect(Goal.fromMap(map..remove('due_date')).dueDate, isNull);
      expect(goal.copyWith(clearDueDate: true).dueDate, isNull);

      // 시간이나 UTC 표기가 섞여 들어와도 로컬 날짜만 남는다.
      final utc = DateTime.utc(2026, 12, 24, 15);
      final local = utc.toLocal();
      expect(
        Goal.fromMap(map..['due_date'] = utc.toIso8601String()).dueDate,
        DateTime(local.year, local.month, local.day),
      );
    });

    test('daysLeft는 시간을 버리고 날짜만 비교한다', () {
      Goal due(DateTime? date) => Goal(
        title: '목표',
        parentId: 1,
        position: 0,
        createdAt: DateTime(2026),
        dueDate: date,
      );
      final now = DateTime(2026, 11, 19, 23, 30);
      expect(due(null).daysLeft(now: now), isNull);
      expect(due(DateTime(2026, 11, 19)).daysLeft(now: now), 0);
      expect(due(DateTime(2026, 11, 20)).daysLeft(now: now), 1);
      expect(due(DateTime(2026, 11, 18)).daysLeft(now: now), -1);
      expect(due(DateTime(2027, 11, 19)).daysLeft(now: now), 365);
    });
  });

  group('MandalartBoard 모델 테스트', () {
    test('MandalartBoard 객체 생성 테스트', () {
      final now = DateTime.now();
      final board = MandalartBoard(
        id: 1,
        centerGoal: '중앙 목표',
        description: '보드 설명',
        createdAt: now,
      );

      expect(board.id, 1);
      expect(board.centerGoal, '중앙 목표');
      expect(board.description, '보드 설명');
      expect(board.createdAt, now);
      expect(board.subGoals, []);
    });

    test('MandalartBoard toMap 변환 테스트', () {
      final now = DateTime.now();
      final board = MandalartBoard(
        id: 1,
        centerGoal: '중앙 목표',
        description: '보드 설명',
        createdAt: now,
        updatedAt: now,
      );

      final map = board.toMap();

      expect(map['id'], 1);
      expect(map['center_goal'], '중앙 목표');
      expect(map['description'], '보드 설명');
      expect(map['created_at'], now.toIso8601String());
      expect(map['updated_at'], now.toIso8601String());
    });

    test('MandalartBoard fromMap 변환 테스트', () {
      final now = DateTime.now();
      final map = {
        'id': 1,
        'center_goal': '중앙 목표',
        'description': '보드 설명',
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      };

      final board = MandalartBoard.fromMap(map);

      expect(board.id, 1);
      expect(board.centerGoal, '중앙 목표');
      expect(board.description, '보드 설명');
      expect(board.subGoals, []);
    });

    test('MandalartBoard overallProgress 계산 테스트', () {
      final now = DateTime.now();
      final goals = [
        Goal(
          title: '목표 1',
          parentId: 1,
          position: 0,
          progress: 100,
          createdAt: now,
        ),
        Goal(
          title: '목표 2',
          parentId: 1,
          position: 1,
          progress: 50,
          createdAt: now,
        ),
        Goal(
          title: '목표 3',
          parentId: 1,
          position: 2,
          progress: 0,
          createdAt: now,
        ),
      ];

      final board = MandalartBoard(
        id: 1,
        centerGoal: '중앙 목표',
        createdAt: now,
        subGoals: goals,
      );

      // (100 + 50 + 0) / 3 = 50
      expect(board.overallProgress, 50);
    });

    test('MandalartBoard overallProgress 빈 목표 테스트', () {
      final now = DateTime.now();
      final board = MandalartBoard(
        id: 1,
        centerGoal: '중앙 목표',
        createdAt: now,
        subGoals: [],
      );

      expect(board.overallProgress, 0);
    });

    test('MandalartBoard copyWith 테스트', () {
      final now = DateTime.now();
      final board = MandalartBoard(
        id: 1,
        centerGoal: '중앙 목표',
        description: '보드 설명',
        createdAt: now,
      );

      final updatedBoard = board.copyWith(
        centerGoal: '수정된 목표',
        description: '수정된 설명',
      );

      expect(updatedBoard.centerGoal, '수정된 목표');
      expect(updatedBoard.description, '수정된 설명');
      expect(updatedBoard.id, 1);
      expect(updatedBoard.createdAt, now);
    });

    test('overallProgress는 제목이 있는 칸만 평균한다', () {
      final now = DateTime.now();
      final board = MandalartBoard(
        centerGoal: '중앙 목표',
        createdAt: now,
        subGoals: [
          Goal(title: '목표', parentId: 1, position: 0, progress: 100, createdAt: now),
          Goal(title: '', parentId: 1, position: 1, createdAt: now),
          Goal(title: '', parentId: 1, position: 2, progress: 50, createdAt: now),
        ],
      );

      expect(board.overallProgress, 100);
    });

    test('copyWith는 clearDescription으로 설명을 지우고, 생략하면 유지한다', () {
      final now = DateTime.now();
      final board = MandalartBoard(
        centerGoal: '중앙 목표',
        description: '보드 설명',
        createdAt: now,
      );
      final goal = Goal(
        title: '목표',
        description: '목표 설명',
        parentId: 1,
        position: 0,
        createdAt: now,
      );

      expect(board.copyWith(clearDescription: true).description, isNull);
      expect(board.copyWith(centerGoal: '수정').description, '보드 설명');
      expect(goal.copyWith(clearDescription: true).description, isNull);
      expect(goal.copyWith(title: '수정').description, '목표 설명');
    });
  });

  group('완료 시각', () {
    final at = DateTime(2026, 12, 3, 9, 30, 15);
    final goal = Goal(
      id: 1,
      title: '칸',
      parentId: 1,
      position: 0,
      progress: 100,
      createdAt: DateTime(2026),
      completedAt: at,
    );
    final item = ChecklistItem(
      id: 2,
      goalId: 1,
      title: '항목',
      isDone: true,
      position: 0,
      createdAt: DateTime(2026),
      completedAt: at,
    );

    test('toMap → fromMap 왕복 후 시각까지 같다', () {
      expect(Goal.fromMap(goal.toMap()).completedAt, at);
      expect(ChecklistItem.fromMap(item.toMap()).completedAt, at);
    });

    test('completed_at 키가 없는 map도 읽힌다', () {
      expect(Goal.fromMap(goal.toMap()..remove('completed_at')).completedAt, isNull);
      expect(
        ChecklistItem.fromMap(item.toMap()..remove('completed_at')).completedAt,
        isNull,
      );
    });

    test('UTC 표기의 완료 시각은 로컬로 읽는다', () {
      final map = goal.toMap()..['completed_at'] = '2026-12-03T01:00:00.000Z';
      final read = Goal.fromMap(map).completedAt!;
      expect(read.isUtc, isFalse);
      expect(read.isAtSameMomentAs(DateTime.utc(2026, 12, 3, 1)), isTrue);
    });

    test('copyWith는 clearCompletedAt으로 지우고, 생략하면 유지한다', () {
      expect(goal.copyWith(clearCompletedAt: true).completedAt, isNull);
      expect(goal.copyWith(title: '수정').completedAt, at);
    });
  });

  group('dueSoonGoals', () {
    final today = DateTime(2026, 12, 3);

    Goal cell(int position, {String title = '칸', int? inDays, int progress = 0}) => Goal(
          id: position,
          title: title,
          parentId: 1,
          position: position,
          progress: progress,
          createdAt: DateTime(2026),
          dueDate: inDays == null ? null : today.add(Duration(days: inDays)),
        );

    MandalartBoard board(int id, List<Goal> goals) =>
        MandalartBoard(id: id, centerGoal: '보드$id', createdAt: DateTime(2026), subGoals: goals);

    test('7일 안이거나 지난 미완료 칸만 급한 순으로, 같은 날은 보드 → 위치 순서다', () {
      final boards = [
        board(1, [
          cell(0, inDays: 3),
          cell(1, inDays: 8),
          cell(2, inDays: 0),
          cell(3, inDays: 1, progress: 100),
          cell(4, title: '', inDays: 1),
          cell(5),
          cell(6, inDays: 3, progress: 50),
        ]),
        board(2, [cell(0, inDays: 7), cell(1, inDays: -2), cell(2, inDays: 3)]),
      ];

      final due = dueSoonGoals(boards, today);

      expect(due.map((d) => d.days), [-2, 0, 3, 3, 3, 7]);
      expect(
        due.map((d) => (d.board.id, d.goal.position)),
        [(2, 1), (1, 2), (1, 0), (1, 6), (2, 2), (2, 0)],
      );
    });

    test('today에 시간이 있어도 날짜만 비교한다', () {
      final boards = [
        board(1, [cell(0, inDays: 0), cell(1, inDays: 7), cell(2, inDays: 8)]),
      ];
      expect(
        dueSoonGoals(boards, DateTime(2026, 12, 3, 23, 59)).map((d) => d.days),
        [0, 7],
      );
    });
  });

  test('ChecklistItem fromMap 변환 테스트', () {
    final item = ChecklistItem.fromMap({
      'id': 1,
      'goal_id': 2,
      'title': '항목',
      'is_done': 1,
      'position': 3,
      'created_at': '2026-01-01T00:00:00.000',
    });

    expect(item.goalId, 2);
    expect(item.title, '항목');
    expect(item.isDone, isTrue);
    expect(item.position, 3);
  });
}
