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
