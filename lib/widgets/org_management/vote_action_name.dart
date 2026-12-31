import 'package:publicos_desktop/l10n/app_localizations.dart';
import 'package:publicos_core/publicos_core.dart';

/// What a vote does, by its type, in the app's language. The words of Core's
/// `actionDisplayName`, which is English only. No default case on purpose: a
/// new vote type does not compile until it has a name here.
String voteActionName(AppLocalizations l10n, VoteHistoryItem vote) {
  final record = _recordName(vote);
  return switch (vote.actionType) {
    VoteActionType.setRecord =>
      record == null ? l10n.voteNameSetRecord : l10n.voteNameSetNamed(record),
    VoteActionType.deleteRecord =>
      record == null ? l10n.voteNameDeleteRecord : l10n.voteNameDeleteNamed(record),
    VoteActionType.addMember => l10n.voteNameAddMember,
    VoteActionType.removeMember => l10n.voteNameRemoveMember,
    VoteActionType.setThreshold => l10n.voteNameSetThreshold,
    VoteActionType.executeSafeTx => l10n.voteNameExecuteSafeTx,
    VoteActionType.registerInboxId => l10n.voteNameRegisterInboxId,
    VoteActionType.removeInboxId => l10n.voteNameRemoveInboxId,
    VoteActionType.updateInboxIdLabel => l10n.voteNameUpdateInboxIdLabel,
    VoteActionType.registerAdditionalWallet => l10n.voteNameRegisterAdditionalWallet,
    VoteActionType.removeWallet => l10n.voteNameRemoveWallet,
    VoteActionType.addSafeModule => l10n.voteNameAddSafeModule,
    VoteActionType.removeSafeModule => l10n.voteNameRemoveSafeModule,
    VoteActionType.addSafeOwner => l10n.voteNameAddSafeOwner,
    VoteActionType.removeSafeOwner => l10n.voteNameRemoveSafeOwner,
    VoteActionType.changeSafeThreshold => l10n.voteNameChangeSafeThreshold,
    VoteActionType.registerApp => l10n.voteNameRegisterApp,
    VoteActionType.removeApp => l10n.voteNameRemoveApp,
    VoteActionType.updateAppDisplayName => l10n.voteNameUpdateAppDisplayName,
    VoteActionType.setAppPointer => l10n.voteNameSetAppPointer,
    VoteActionType.removeAppPointer => l10n.voteNameRemoveAppPointer,
    VoteActionType.registerBSP => l10n.voteNameRegisterBSP,
    VoteActionType.removeBSP => l10n.voteNameRemoveBSP,
    VoteActionType.updateBSPTitle => l10n.voteNameUpdateBSPTitle,
    VoteActionType.setBSPPointer => l10n.voteNameSetBSPPointer,
    VoteActionType.removeBSPPointer => l10n.voteNameRemoveBSPPointer,
    VoteActionType.registerSocialServer => l10n.voteNameRegisterSocialServer,
    VoteActionType.removeSocialServer => l10n.voteNameRemoveSocialServer,
    VoteActionType.updateSocialServerTitle => l10n.voteNameUpdateSocialServerTitle,
    VoteActionType.setSocialServerPointer => l10n.voteNameSetSocialServerPointer,
    VoteActionType.removeSocialServerPointer => l10n.voteNameRemoveSocialServerPointer,
    VoteActionType.requestParent => l10n.voteNameRequestParent,
    VoteActionType.cancelParentRequest => l10n.voteNameCancelParentRequest,
    VoteActionType.acceptChild => l10n.voteNameAcceptChild,
    VoteActionType.releaseChild => l10n.voteNameReleaseChild,
    VoteActionType.executeOnDescendantSafe => l10n.voteNameExecuteOnDescendantSafe,
    VoteActionType.executeOnDescendant => l10n.voteNameExecuteOnDescendant,
    VoteActionType.removeAllVouches => l10n.voteNameRemoveAllVouches,
    VoteActionType.suspendAccount => l10n.voteNameSuspendAccount,
    VoteActionType.unsuspendAccount => l10n.voteNameUnsuspendAccount,
    VoteActionType.daoRecoveryFullReset => l10n.voteNameDaoRecoveryFullReset,
    VoteActionType.grantingPaused => l10n.voteNameGrantingPaused,
    VoteActionType.accountCreationPaused => l10n.voteNameAccountCreationPaused,
    VoteActionType.createOrgSubdomain => l10n.voteNameCreateOrgSubdomain,
    VoteActionType.renameOrgSubdomain => l10n.voteNameRenameOrgSubdomain,
    VoteActionType.deleteOrgSubdomain => l10n.voteNameDeleteOrgSubdomain,
    VoteActionType.executeOnOwnSubSafe => l10n.voteNameExecuteOnOwnSubSafe,
    VoteActionType.setMultipleRecords => l10n.voteNameSetMultipleRecords,
    VoteActionType.payDomain => l10n.voteNamePayDomain,
    VoteActionType.changeName => l10n.voteNameChangeName,
    VoteActionType.setQuorumBps => l10n.voteNameSetQuorumBps,
    VoteActionType.setVoteDuration => l10n.voteNameSetVoteDuration,
    VoteActionType.setMaxOpenVotes => l10n.voteNameSetMaxOpenVotes,
    VoteActionType.setWaitFullPeriod => l10n.voteNameSetWaitFullPeriod,
    VoteActionType.payPenalties => l10n.voteNamePayPenalties,
    VoteActionType.setChildLock => l10n.voteNameSetChildLock,
    VoteActionType.setProposerCap => l10n.voteNameSetProposerCap,
    VoteActionType.setVetoer => l10n.voteNameSetVetoer,
    VoteActionType.cancelVote => l10n.voteNameCancelVote,
    VoteActionType.setCancelCooldown => l10n.voteNameSetCancelCooldown,
    VoteActionType.deleteMultipleRecords => l10n.voteNameDeleteMultipleRecords,
  };
}

/// `profile.cover_image` reads "Cover Image"; null when the vote names no record.
String? _recordName(VoteHistoryItem vote) {
  final last = (vote.parameters['keyParam'] as String? ?? '').split('.').last;
  if (last.isEmpty) return null;
  final words = last.replaceAllMapped(RegExp(r'_([a-z])'), (m) => ' ${m.group(1)!.toUpperCase()}');
  return '${words[0].toUpperCase()}${words.substring(1)}';
}
