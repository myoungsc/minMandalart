enum GoalStatus { empty, todo, inProgress, done }

/// 로컬 기준 날짜만 남긴다. 마감일은 저장할 때도 읽을 때도 이 함수를 거친다.
DateTime dateOnly(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

class ChecklistItem {
  final int? id;
  final int goalId;
  final String title;
  final bool isDone;
  final int position;
  final DateTime createdAt;
  final DateTime? completedAt;

  ChecklistItem({
    this.id,
    required this.goalId,
    required this.title,
    this.isDone = false,
    required this.position,
    required this.createdAt,
    this.completedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'goal_id': goalId,
      'title': title,
      'is_done': isDone ? 1 : 0,
      'position': position,
      'created_at': createdAt.toIso8601String(),
      'completed_at': completedAt?.toIso8601String(),
    };
  }

  factory ChecklistItem.fromMap(Map<String, dynamic> map) {
    return ChecklistItem(
      id: map['id'] as int?,
      goalId: map['goal_id'] as int,
      title: map['title'] as String,
      isDone: (map['is_done'] as int) == 1,
      position: map['position'] as int,
      createdAt: DateTime.parse(map['created_at'] as String),
      // 예전 백업 파일에는 이 키가 없다.
      completedAt: map['completed_at'] != null
          ? DateTime.parse(map['completed_at'] as String)
          : null,
    );
  }
}

class Goal {
  final int? id;
  final String title;
  final String? description;
  final int parentId;
  final int position;
  final bool isCompleted;
  final int progress;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? dueDate;
  final DateTime? completedAt;
  final List<ChecklistItem> checklistItems;

  Goal({
    this.id,
    required this.title,
    this.description,
    required this.parentId,
    required this.position,
    this.isCompleted = false,
    this.progress = 0,
    required this.createdAt,
    this.updatedAt,
    DateTime? dueDate,
    this.completedAt,
    this.checklistItems = const [],
  }) : dueDate = dueDate == null ? null : dateOnly(dueDate);

  /// 마감일까지 남은 날 수(오늘 0, 지났으면 음수). 마감일이 없으면 null.
  /// 서머타임으로 하루가 23시간인 날에도 맞도록 UTC 날짜끼리 뺀다.
  int? daysLeft({DateTime? now}) {
    final due = dueDate;
    if (due == null) return null;
    final today = dateOnly(now ?? DateTime.now());
    return DateTime.utc(due.year, due.month, due.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
  }

  GoalStatus get status {
    if (title.isEmpty) return GoalStatus.empty;
    if (progress >= 100) return GoalStatus.done;
    return progress > 0 ? GoalStatus.inProgress : GoalStatus.todo;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'parent_id': parentId,
      'position': position,
      'is_completed': isCompleted ? 1 : 0,
      'progress': progress,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'due_date': dueDate?.toIso8601String(),
      'completed_at': completedAt?.toIso8601String(),
    };
  }

  factory Goal.fromMap(
    Map<String, dynamic> map, {
    List<ChecklistItem> checklistItems = const [],
  }) {
    return Goal(
      id: map['id'] as int?,
      title: map['title'] as String,
      description: map['description'] as String?,
      parentId: map['parent_id'] as int,
      position: map['position'] as int,
      isCompleted: (map['is_completed'] as int) == 1,
      progress: map['progress'] as int,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at'] as String)
          : null,
      // 예전 백업 파일에는 이 키가 없다.
      dueDate: map['due_date'] != null
          ? DateTime.parse(map['due_date'] as String)
          : null,
      completedAt: map['completed_at'] != null
          ? DateTime.parse(map['completed_at'] as String)
          : null,
      checklistItems: checklistItems,
    );
  }

  Goal copyWith({
    int? id,
    String? title,
    String? description,
    bool clearDescription = false,
    int? parentId,
    int? position,
    bool? isCompleted,
    int? progress,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? dueDate,
    bool clearDueDate = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    List<ChecklistItem>? checklistItems,
  }) {
    return Goal(
      id: id ?? this.id,
      title: title ?? this.title,
      description: clearDescription ? null : description ?? this.description,
      parentId: parentId ?? this.parentId,
      position: position ?? this.position,
      isCompleted: isCompleted ?? this.isCompleted,
      progress: progress ?? this.progress,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      dueDate: clearDueDate ? null : dueDate ?? this.dueDate,
      completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
      checklistItems: checklistItems ?? this.checklistItems,
    );
  }
}

class MandalartBoard {
  final int? id;
  final String centerGoal;
  final String? description;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final List<Goal> subGoals;

  MandalartBoard({
    this.id,
    required this.centerGoal,
    this.description,
    required this.createdAt,
    this.updatedAt,
    this.subGoals = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'center_goal': centerGoal,
      'description': description,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  factory MandalartBoard.fromMap(Map<String, dynamic> map, {List<Goal>? goals}) {
    return MandalartBoard(
      id: map['id'] as int?,
      centerGoal: map['center_goal'] as String,
      description: map['description'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at'] as String)
          : null,
      subGoals: goals ?? [],
    );
  }

  MandalartBoard copyWith({
    int? id,
    String? centerGoal,
    String? description,
    bool clearDescription = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<Goal>? subGoals,
  }) {
    return MandalartBoard(
      id: id ?? this.id,
      centerGoal: centerGoal ?? this.centerGoal,
      description: clearDescription ? null : description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      subGoals: subGoals ?? this.subGoals,
    );
  }

  int get filledCount => subGoals.where((g) => g.title.isNotEmpty).length;

  int get completedCount =>
      subGoals.where((g) => g.status == GoalStatus.done).length;

  int get overallProgress {
    final filledGoals = subGoals.where((goal) => goal.title.isNotEmpty);
    if (filledGoals.isEmpty) return 0;
    final totalProgress = filledGoals.fold<int>(0, (sum, goal) => sum + goal.progress);
    return totalProgress ~/ filledGoals.length;
  }
}

/// 홈 "마감 임박"의 한 줄. [days]는 남은 일수(오늘 0, 지났으면 음수).
typedef DueGoal = ({MandalartBoard board, Goal goal, int days});

/// 완료하지 않았고 마감이 [withinDays]일 안이거나 이미 지난 칸을 급한 순으로 돌려준다.
List<DueGoal> dueSoonGoals(
  List<MandalartBoard> boards,
  DateTime today, {
  int withinDays = 7,
}) {
  final found = <DueGoal>[
    for (final board in boards)
      for (final goal in board.subGoals)
        if (goal.status == GoalStatus.todo || goal.status == GoalStatus.inProgress)
          if (goal.daysLeft(now: today) case final days? when days <= withinDays)
            (board: board, goal: goal, days: days),
  ];
  // List.sort는 같은 값의 순서를 보장하지 않는다. 같은 날이면 찾은 순서(보드 → 칸 위치)를 지킨다.
  final indexed = found.indexed.toList()
    ..sort((a, b) {
      final byDays = a.$2.days.compareTo(b.$2.days);
      return byDays != 0 ? byDays : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}
