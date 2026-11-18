/// An answer to a command Hermes wants your OK for. The names are the ones
/// Hermes takes at `POST /v1/runs/{id}/approval`.
enum ApprovalChoice {
  once('Allow once', 'Allowed once'),
  session('Allow for this chat', 'Allowed for this chat'),
  always('Always allow', 'Always allowed'),
  deny('Deny', 'Denied');

  const ApprovalChoice(this.label, this.done);

  /// The button.
  final String label;

  /// What the card says once it is answered.
  final String done;

  static ApprovalChoice? fromWire(Object? value) {
    final name = value?.toString().trim().toLowerCase();
    for (final choice in values) {
      if (choice.name == name) {
        return choice;
      }
    }
    return null;
  }
}

enum ApprovalStatus { waiting, sending, answered, expired }

/// A command Hermes paused on until you allow or deny it (an `approval.request`
/// in the reply stream). Hermes denies it on its own after its approval
/// timeout (5 minutes by default), and when the reply ends.
///
/// Lives only while the reply does: it is not saved with the chat.
class ApprovalRequest {
  ApprovalRequest({
    required this.runId,
    required this.command,
    this.requestId,
    this.description = '',
    List<ApprovalChoice>? choices,
  }) : choices = _withDeny(choices);

  /// The reply's run (the completion id), where the answer goes.
  final String runId;

  /// This request within the run, when Hermes names it.
  final String? requestId;

  /// The command, with credentials already blanked out by Hermes.
  final String command;

  /// Why it was flagged ("recursive delete").
  final String description;

  /// The answers Hermes accepts for this one, in order; always ends in deny.
  final List<ApprovalChoice> choices;

  ApprovalStatus status = ApprovalStatus.waiting;
  ApprovalChoice? answer;

  /// Why the last answer did not reach Hermes; it can be tried again.
  String? error;

  bool get open =>
      status == ApprovalStatus.waiting || status == ApprovalStatus.sending;

  /// Null when [payload] is not an approval Hermsy can answer (no run id).
  static ApprovalRequest? fromPayload(Map<String, dynamic> payload) {
    final runId = payload['run_id']?.toString().trim() ?? '';
    if (runId.isEmpty) {
      return null;
    }
    final raw = payload['choices'];
    final requestId = payload['request_id']?.toString().trim();
    return ApprovalRequest(
      runId: runId,
      requestId: requestId == null || requestId.isEmpty ? null : requestId,
      command: payload['command']?.toString().trim() ?? '',
      description: payload['description']?.toString().trim() ?? '',
      choices: raw is List
          ? [for (final item in raw) ?ApprovalChoice.fromWire(item)]
          : null,
    );
  }

  static List<ApprovalChoice> _withDeny(List<ApprovalChoice>? choices) {
    final allowed = <ApprovalChoice>{
      for (final choice in choices ?? const <ApprovalChoice>[])
        if (choice != ApprovalChoice.deny) choice,
    };
    return [
      if (allowed.isEmpty) ApprovalChoice.once else ...allowed,
      ApprovalChoice.deny,
    ];
  }
}

/// What the card says once it is settled: "Allowed once", or that Hermes
/// stopped waiting.
String approvalOutcome(ApprovalRequest request) {
  final answer = request.answer;
  return request.status == ApprovalStatus.answered && answer != null
      ? answer.done
      : 'Not answered: Hermes stopped waiting';
}

/// The line a settled approval leaves in the reply's tool trail, so it is
/// still on record after the card is gone: "🔐 Allowed once · rm -rf build".
String approvalTrailLine(ApprovalRequest request) {
  final command = request.command.replaceAll(RegExp(r'\s+'), ' ').trim();
  final shown = command.length > 80 ? '${command.substring(0, 79)}…' : command;
  final outcome = approvalOutcome(request);
  return shown.isEmpty ? '🔐 $outcome' : '🔐 $outcome · $shown';
}
