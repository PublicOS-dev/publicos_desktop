/// A send that came back without a transaction hash.
class SendNotAccepted implements Exception {
  SendNotAccepted(this.reason);

  /// What Core kept in `PublicOS.lastError`.
  final String? reason;

  /// True when the node answered and said no: nothing was sent. False when no
  /// answer came: it may still go through, so sending again could pay twice.
  /// "Already known" and "nonce too low" are answers too, but they mean an
  /// earlier try got in.
  bool get refused {
    final String r = (reason ?? '').toLowerCase();
    if (!r.contains('rpcerror')) return false;
    return !r.contains('known') && !r.contains('nonce');
  }

  @override
  String toString() => 'SendNotAccepted: $reason';
}
