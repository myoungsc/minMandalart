import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../../models/goal_model.dart';

class SQLiteHelper {
  static final SQLiteHelper instance = SQLiteHelper._init();
  static Database? _database;

  SQLiteHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('mandalart.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 5,
      // SQLite는 연결마다 외래 키가 꺼져 있어 켜야 ON DELETE CASCADE가 동작함
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _createDB,
      onUpgrade: upgrade,
    );
  }

  static Future<void> upgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) await migrateToV2(db);
    if (oldVersion < 3) await _createChecklistTable(db);
    if (oldVersion < 4) await db.execute('ALTER TABLE goals ADD COLUMN due_date TEXT');
    if (oldVersion < 5) await _addCompletedAt(db);
  }

  /// v5: 완료한 시각. 기존 완료 항목은 null로 둔다(과거 시각을 지어내지 않는다).
  static Future<void> _addCompletedAt(DatabaseExecutor db) async {
    await db.execute('ALTER TABLE goals ADD COLUMN completed_at TEXT');
    await db.execute('ALTER TABLE checklist_items ADD COLUMN completed_at TEXT');
  }

  /// 진행률과 완료 시각을 함께 쓰는 SET 절. 인자 순서: [progress, progress, now, now].
  /// - 100 미만이 되면 완료 시각을 지운다.
  /// - 이미 100이던 칸은 완료 시각을 그대로 둔다(첫 완료 시각 유지).
  /// - 100 미만에서 100이 되는 순간에만 지금 시각을 쓴다.
  /// SQLite는 SET의 오른쪽 식을 모두 바꾸기 전 값으로 계산하므로 CASE 안의 progress는 이전 진행률이다.
  static const _progressSet = '''
    progress = ?,
    completed_at = CASE
      WHEN ? < 100 THEN NULL
      WHEN progress >= 100 THEN completed_at
      ELSE ?
    END,
    updated_at = ?
  ''';

  // completed_at은 여기에 넣지 않는다. upgrade()의 v3에서도 불리므로 넣으면 v5의 ALTER가 중복 컬럼으로 실패한다.
  static Future<void> _createChecklistTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE checklist_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        goal_id INTEGER NOT NULL,
        title TEXT NOT NULL,
        is_done INTEGER NOT NULL DEFAULT 0,
        position INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (goal_id) REFERENCES goals (id) ON DELETE CASCADE
      )
    ''');
  }

  /// 예전 버전에서 남은 데이터 정리: 삭제된 보드의 목표, 중복 칸 제거 후 빠진 칸(0~7) 채우기
  static Future<void> migrateToV2(DatabaseExecutor db) async {
    await db.execute(
      'DELETE FROM goals WHERE parent_id NOT IN (SELECT id FROM mandalart_boards)',
    );
    await db.execute(
      'DELETE FROM goals WHERE id NOT IN (SELECT MAX(id) FROM goals GROUP BY parent_id, position)',
    );
    await db.execute('''
      WITH RECURSIVE positions(position) AS (
        SELECT 0 UNION ALL SELECT position + 1 FROM positions WHERE position < 7
      )
      INSERT INTO goals (title, parent_id, position, is_completed, progress, created_at)
      SELECT '', b.id, p.position, 0, 0, b.created_at
      FROM mandalart_boards b CROSS JOIN positions p
      WHERE NOT EXISTS (
        SELECT 1 FROM goals g WHERE g.parent_id = b.id AND g.position = p.position
      )
    ''');
  }

  Future<void> _createDB(Database db, int version) async {
    const idType = 'INTEGER PRIMARY KEY AUTOINCREMENT';
    const textType = 'TEXT NOT NULL';
    const intType = 'INTEGER NOT NULL';
    const textTypeNullable = 'TEXT';

    await db.execute('''
      CREATE TABLE mandalart_boards (
        id $idType,
        center_goal $textType,
        description $textTypeNullable,
        created_at $textType,
        updated_at $textTypeNullable
      )
    ''');

    await db.execute('''
      CREATE TABLE goals (
        id $idType,
        title $textType,
        description $textTypeNullable,
        parent_id $intType,
        position $intType,
        is_completed $intType,
        progress $intType,
        created_at $textType,
        updated_at $textTypeNullable,
        due_date $textTypeNullable,
        FOREIGN KEY (parent_id) REFERENCES mandalart_boards (id) ON DELETE CASCADE
      )
    ''');

    await _createChecklistTable(db);
    await _addCompletedAt(db);
  }

  // MandalartBoard CRUD Operations

  Future<int> createMandalartBoard(MandalartBoard board) async {
    final db = await database;
    return await db.insert('mandalart_boards', board.toMap());
  }

  /// 보드와 빈 칸 8개를 함께 만든다. 중간에 실패하면 전부 취소된다.
  Future<int> createBoardWithEmptyGoals(MandalartBoard board) async {
    final db = await database;
    return db.transaction((txn) async {
      final boardId = await txn.insert('mandalart_boards', board.toMap());
      for (int position = 0; position < 8; position++) {
        final goal = Goal(
          title: '',
          parentId: boardId,
          position: position,
          createdAt: board.createdAt,
        );
        await txn.insert('goals', goal.toMap());
      }
      return boardId;
    });
  }

  Future<MandalartBoard?> readMandalartBoard(int id) async {
    final db = await database;
    final maps = await db.query(
      'mandalart_boards',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isEmpty) return null;

    final items = await db.rawQuery(
      '''
      SELECT c.* FROM checklist_items c
      JOIN goals g ON g.id = c.goal_id
      WHERE g.parent_id = ?
      ORDER BY c.position, c.id
      ''',
      [id],
    );
    final itemsByGoal = <int, List<ChecklistItem>>{};
    for (final map in items) {
      final item = ChecklistItem.fromMap(map);
      (itemsByGoal[item.goalId] ??= []).add(item);
    }

    final goals = await readGoalsByBoardId(id);
    return MandalartBoard.fromMap(
      maps.first,
      goals: [
        for (final goal in goals)
          goal.copyWith(checklistItems: itemsByGoal[goal.id] ?? const []),
      ],
    );
  }

  Future<List<MandalartBoard>> readAllMandalartBoards() async {
    final db = await database;
    const orderBy = 'created_at DESC';
    final result = await db.query('mandalart_boards', orderBy: orderBy);

    final boards = <MandalartBoard>[];
    for (final map in result) {
      final boardId = map['id'] as int;
      final goals = await readGoalsByBoardId(boardId);
      boards.add(MandalartBoard.fromMap(map, goals: goals));
    }

    return boards;
  }

  /// 백업용: 모든 보드를 체크리스트까지 읽는다.
  Future<List<MandalartBoard>> readAllBoardsFull() async {
    final db = await database;
    final rows = await db.query(
      'mandalart_boards',
      columns: ['id'],
      orderBy: 'created_at DESC',
    );
    final boards = <MandalartBoard>[];
    for (final row in rows) {
      final board = await readMandalartBoard(row['id'] as int);
      if (board != null) boards.add(board);
    }
    return boards;
  }

  /// [from]부터 지금까지 사용자가 직접 완료 표시한 개수.
  /// 체크리스트 항목은 항목 수만큼, 체크리스트가 없는 칸은 칸 하나로 센다.
  /// 체크리스트가 있는 칸은 항목으로 이미 셌으므로 다시 세지 않는다.
  /// 지금보다 뒤의 시각(시계가 앞서 있던 기기의 백업 등)은 세지 않는다.
  Future<int> countCompletedSince(DateTime from) async {
    final db = await database;
    final since = from.toIso8601String();
    final now = DateTime.now().toIso8601String();
    final rows = await db.rawQuery(
      '''
      SELECT
        (SELECT COUNT(*) FROM checklist_items WHERE completed_at BETWEEN ? AND ?) +
        (SELECT COUNT(*) FROM goals g
          WHERE g.completed_at BETWEEN ? AND ?
            AND NOT EXISTS (SELECT 1 FROM checklist_items c WHERE c.goal_id = g.id)) AS n
      ''',
      [since, now, since, now],
    );
    return rows.first['n'] as int;
  }

  /// 보드를 칸·체크리스트까지 한 트랜잭션으로 넣는다. id는 새로 발급하고 새 보드 id 목록을 반환한다.
  /// [replace]면 기존 보드를 모두 지운 뒤 넣는다(CASCADE로 칸·체크리스트도 삭제).
  Future<List<int>> importBoards(List<MandalartBoard> boards, {required bool replace}) async {
    final db = await database;
    return db.transaction((txn) async {
      if (replace) await txn.delete('mandalart_boards');
      final ids = <int>[];
      for (final board in boards) {
        final boardId = await txn.insert(
          'mandalart_boards',
          board.toMap()..remove('id'),
        );
        ids.add(boardId);
        for (final goal in board.subGoals) {
          final items = goal.checklistItems;
          // _syncGoalProgress는 updated_at을 덮어쓰므로 여기서 계산한다.
          final progress = items.isEmpty
              ? goal.progress
              : items.where((i) => i.isDone).length * 100 ~/ items.length;
          final goalMap = goal.toMap()
            ..remove('id')
            ..['parent_id'] = boardId
            ..['progress'] = progress;
          // 손으로 고친 백업이 "완료가 아닌데 완료 시각이 있는" 상태를 만들지 못하게 한다.
          if (progress < 100) goalMap['completed_at'] = null;
          final goalId = await txn.insert('goals', goalMap);
          for (final item in items) {
            final itemMap = item.toMap()
              ..remove('id')
              ..['goal_id'] = goalId;
            if (!item.isDone) itemMap['completed_at'] = null;
            await txn.insert('checklist_items', itemMap);
          }
        }
      }
      return ids;
    });
  }

  Future<int> updateMandalartBoard(MandalartBoard board) async {
    final db = await database;
    return await db.update(
      'mandalart_boards',
      board.toMap(),
      where: 'id = ?',
      whereArgs: [board.id],
    );
  }

  Future<int> deleteMandalartBoard(int id) async {
    final db = await database;
    return await db.delete(
      'mandalart_boards',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // Goal CRUD Operations

  Future<int> createGoal(Goal goal) async {
    final db = await database;
    return await db.insert('goals', goal.toMap());
  }

  Future<Goal?> readGoal(int id) async {
    final db = await database;
    final maps = await db.query(
      'goals',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return Goal.fromMap(maps.first);
    }
    return null;
  }

  Future<List<Goal>> readGoalsByBoardId(int boardId) async {
    final db = await database;
    const orderBy = 'position ASC';
    final result = await db.query(
      'goals',
      where: 'parent_id = ?',
      whereArgs: [boardId],
      orderBy: orderBy,
    );

    return result.map((map) => Goal.fromMap(map)).toList();
  }

  Future<int> updateGoal(Goal goal) async {
    final db = await database;
    return await db.update(
      'goals',
      goal.toMap(),
      where: 'id = ?',
      whereArgs: [goal.id],
    );
  }

  Future<int> deleteGoal(int id) async {
    final db = await database;
    return await db.delete(
      'goals',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 제목과 메모만 저장한다. 진행률은 체크리스트와 완료 토글이 관리한다.
  Future<void> updateGoalText(int goalId, String title, String? description) async {
    final db = await database;
    await db.update(
      'goals',
      {
        'title': title,
        'description': description,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [goalId],
    );
  }

  /// 칸의 내용과 체크리스트를 모두 지워 빈 칸으로 되돌린다.
  Future<void> clearGoal(int goalId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'checklist_items',
        where: 'goal_id = ?',
        whereArgs: [goalId],
      );
      await txn.update(
        'goals',
        {
          'title': '',
          'description': null,
          'progress': 0,
          'due_date': null,
          'completed_at': null,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [goalId],
      );
    });
  }

  /// 비우기 전 상태로 되돌린다. clearGoal은 행을 지우지 않으므로 goal id는 그대로다.
  /// 진행률·마감일·수정 시각은 받은 값 그대로 쓴다. _syncGoalProgress를 부르지 않는다
  /// (부르면 수정 시각이 지금으로 바뀐다).
  Future<void> restoreGoal(Goal goal) async {
    final db = await database;
    await db.transaction((txn) async {
      // 되돌리기 전에 새로 넣은 항목이 있어도 비우기 전 상태와 똑같이 맞춘다.
      await txn.delete(
        'checklist_items',
        where: 'goal_id = ?',
        whereArgs: [goal.id],
      );
      await txn.update(
        'goals',
        goal.toMap()..remove('id'),
        where: 'id = ?',
        whereArgs: [goal.id],
      );
      for (final item in goal.checklistItems) {
        await txn.insert('checklist_items', item.toMap()..remove('id'));
      }
    });
  }

  /// 마감일은 시간 없이 날짜만 저장한다. null이면 지운다.
  Future<void> setGoalDueDate(int goalId, DateTime? date) async {
    final db = await database;
    await db.update(
      'goals',
      {
        'due_date': date == null ? null : dateOnly(date).toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [goalId],
    );
  }

  /// 체크리스트가 없는 칸만 완료 표시할 수 있다. 있으면 진행률은 항목으로 계산된다.
  Future<void> setGoalCompleted(int goalId, bool isCompleted) async {
    final db = await database;
    final progress = isCompleted ? 100 : 0;
    final now = DateTime.now().toIso8601String();
    await db.rawUpdate(
      '''
      UPDATE goals SET $_progressSet
      WHERE id = ?
        AND NOT EXISTS (SELECT 1 FROM checklist_items WHERE goal_id = ?)
      ''',
      [progress, progress, now, now, goalId, goalId],
    );
  }

  // Checklist CRUD Operations: 변경할 때마다 칸의 진행률을 같은 트랜잭션에서 다시 계산한다.

  Future<int> addChecklistItem(int goalId, String title) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = await txn.rawInsert(
        '''
        INSERT INTO checklist_items (goal_id, title, position, created_at)
        SELECT ?, ?, COALESCE(MAX(position) + 1, 0), ?
        FROM checklist_items WHERE goal_id = ?
        ''',
        [goalId, title, DateTime.now().toIso8601String(), goalId],
      );
      await _syncGoalProgress(txn, goalId);
      return id;
    });
  }

  Future<void> setChecklistItemDone(ChecklistItem item, bool isDone) async {
    final db = await database;
    await db.transaction((txn) async {
      final done = isDone ? 1 : 0;
      await txn.rawUpdate(
        '''
        UPDATE checklist_items SET
          completed_at = CASE
            WHEN ? = 0 THEN NULL
            WHEN is_done = 1 THEN completed_at
            ELSE ?
          END,
          is_done = ?
        WHERE id = ?
        ''',
        [done, DateTime.now().toIso8601String(), done, item.id],
      );
      await _syncGoalProgress(txn, item.goalId);
    });
  }

  Future<void> deleteChecklistItem(ChecklistItem item) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'checklist_items',
        where: 'id = ?',
        whereArgs: [item.id],
      );
      await _syncGoalProgress(txn, item.goalId);
    });
  }

  /// 완료 항목 수 / 전체 항목 수. 항목이 하나도 없으면 0으로 되돌린다.
  Future<void> _syncGoalProgress(DatabaseExecutor db, int goalId) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(is_done) * 100 / COUNT(*), 0) AS progress FROM checklist_items WHERE goal_id = ?',
      [goalId],
    );
    final progress = rows.first['progress'] as int;
    final now = DateTime.now().toIso8601String();
    await db.rawUpdate(
      'UPDATE goals SET $_progressSet WHERE id = ?',
      [progress, progress, now, now, goalId],
    );
  }

  Future<void> close() async {
    final db = await database;
    await db.close();
  }
}
