import 'dart:convert';

class SyncChange {
  const SyncChange({
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.changedAt,
    required this.sequence,
    required this.payload,
  });

  final String entityType;
  final String entityId;
  final String operation;
  final int changedAt;
  final int sequence;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() => {
    'entityType': entityType,
    'entityId': entityId,
    'operation': operation,
    'changedAt': changedAt,
    'sequence': sequence,
    'payload': payload,
  };

  String encode() => jsonEncode(toJson());

  factory SyncChange.fromJson(Map<String, dynamic> json) {
    final payload = json['payload'];
    if (json['entityType'] is! String ||
        json['entityId'] is! String ||
        json['operation'] is! String ||
        json['changedAt'] is! int ||
        json['sequence'] is! int ||
        payload is! Map) {
      throw const FormatException('invalid sync change');
    }
    return SyncChange(
      entityType: json['entityType'] as String,
      entityId: json['entityId'] as String,
      operation: json['operation'] as String,
      changedAt: json['changedAt'] as int,
      sequence: json['sequence'] as int,
      payload: Map<String, dynamic>.from(payload),
    );
  }

  factory SyncChange.decode(String value) =>
      SyncChange.fromJson(jsonDecode(value) as Map<String, dynamic>);
}

class SyncBatch {
  const SyncBatch({
    required this.homeId,
    required this.afterSequence,
    required this.changes,
  });

  final String homeId;
  final int afterSequence;
  final List<SyncChange> changes;

  Map<String, dynamic> toJson() => {
    'homeId': homeId,
    'afterSequence': afterSequence,
    'changes': changes.map((change) => change.toJson()).toList(),
  };

  String encode() => jsonEncode(toJson());

  factory SyncBatch.fromJson(Map<String, dynamic> json) {
    final rawChanges = json['changes'];
    if (json['homeId'] is! String ||
        json['afterSequence'] is! int ||
        (json['afterSequence'] as int) < 0 ||
        rawChanges is! List ||
        rawChanges.length > 1000) {
      throw const FormatException('invalid sync batch');
    }
    return SyncBatch(
      homeId: json['homeId'] as String,
      afterSequence: json['afterSequence'] as int,
      changes: rawChanges
          .map((change) => SyncChange.fromJson(Map<String, dynamic>.from(change as Map)))
          .toList(),
    );
  }

  factory SyncBatch.decode(String value) =>
      SyncBatch.fromJson(jsonDecode(value) as Map<String, dynamic>);
}
