class SyncPeer {
  const SyncPeer({
    required this.id,
    required this.endpoint,
    required this.transport,
    required this.enabled,
    required this.lastSequence,
  });

  final String id;
  final String? endpoint;
  final String transport;
  final bool enabled;
  final int lastSequence;
}
