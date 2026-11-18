import 'package:flutter/material.dart';

import '../models/approval.dart';
import '../theme/app_theme.dart';
import 'ui/frank_buttons.dart';

/// A command Hermes paused on until you allow or deny it: what it wants to
/// run, why it was flagged, and the answers Hermes accepts. Once answered
/// (or once Hermes stops waiting) it folds into one quiet line; the reply's
/// tool trail keeps that line after the reply ends.
class ApprovalCard extends StatelessWidget {
  const ApprovalCard({
    super.key,
    required this.request,
    required this.onAnswer,
  });

  final ApprovalRequest request;
  final void Function(ApprovalChoice choice)? onAnswer;

  @override
  Widget build(BuildContext context) {
    final resize = AppMotion.reduced(context) ? Duration.zero : AppMotion.short;
    return AnimatedSize(
      duration: resize,
      curve: AppMotion.standard,
      alignment: Alignment.topLeft,
      child: request.open ? _open(context) : _settled(),
    );
  }

  Widget _open(BuildContext context) {
    final sending = request.status == ApprovalStatus.sending;
    final description = request.description.isEmpty
        ? null
        : '${request.description[0].toUpperCase()}'
              '${request.description.substring(1)}';
    final answer = onAnswer;
    return Semantics(
      container: true,
      label: 'Hermes needs your OK to run a command',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpace.x4),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: AppColors.amber.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, size: 18, color: AppColors.amber),
                const SizedBox(width: AppSpace.x2),
                Expanded(
                  child: Text('Hermes needs your OK', style: AppText.label),
                ),
              ],
            ),
            if (description != null) ...[
              const SizedBox(height: AppSpace.x1),
              Text(description, style: AppText.bodySmall),
            ],
            if (request.command.isNotEmpty) ...[
              const SizedBox(height: AppSpace.x3),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.x3,
                  vertical: AppSpace.x2,
                ),
                decoration: BoxDecoration(
                  color: AppColors.codeBg,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(request.command, style: AppText.code),
                ),
              ),
            ],
            const SizedBox(height: AppSpace.x3),
            Wrap(
              spacing: AppSpace.x2,
              runSpacing: AppSpace.x2,
              children: [
                for (final choice in request.choices)
                  _button(
                    choice,
                    sending || answer == null ? null : () => answer(choice),
                    busy: sending && request.answer == choice,
                  ),
              ],
            ),
            if (request.error case final error?) ...[
              const SizedBox(height: AppSpace.x2),
              Text(
                error,
                style: AppText.caption.copyWith(color: AppColors.danger),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _button(
    ApprovalChoice choice,
    VoidCallback? onPressed, {
    required bool busy,
  }) {
    if (choice == ApprovalChoice.once) {
      return GoldButton(
        label: choice.label,
        onPressed: onPressed,
        busy: busy,
        expanded: false,
        height: 40,
      );
    }
    return GhostButton(
      label: busy ? 'Sending…' : choice.label,
      onPressed: onPressed,
      danger: choice == ApprovalChoice.deny,
      height: 40,
    );
  }

  Widget _settled() {
    final answer = request.status == ApprovalStatus.answered
        ? request.answer
        : null;
    final denied = answer == ApprovalChoice.deny;
    final label = approvalOutcome(request);
    final command = request.command.replaceAll(RegExp(r'\s+'), ' ').trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.x1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              denied || answer == null
                  ? Icons.block_rounded
                  : Icons.check_rounded,
              size: 14,
              color: AppColors.hint,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              command.isEmpty ? label : '$label · $command',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: AppColors.hint),
            ),
          ),
        ],
      ),
    );
  }
}
