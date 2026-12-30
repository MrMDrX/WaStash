import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:wastash/repositories/status_repository.dart';
import 'package:wastash/utils/extensions.dart';
import 'package:wastash/widgets/options_modal.dart';

/// Lets the user pick WhatsApp or WhatsApp Business, explains the folder
/// to select, then opens the system folder picker. Returns true when
/// access was granted. Failures are shown to the user, not swallowed.
Future<bool> showStatusAccessSheet(BuildContext context) async {
  final business = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) => OptionsModal(
      title: sheetContext.l10n.selectStatusFolder,
      message: sheetContext.l10n.accessHowTo,
      options: [
        OptionItem(
          label: 'WhatsApp',
          isHorizontal: true,
          onTap: () => Navigator.pop(sheetContext, false),
        ),
        OptionItem(
          label: 'WhatsApp Business',
          isHorizontal: true,
          onTap: () => Navigator.pop(sheetContext, true),
        ),
        OptionItem(
          label: sheetContext.l10n.cancel,
          isHorizontal: true,
          onTap: () => Navigator.pop(sheetContext),
        ),
      ],
    ),
  );
  if (business == null || !context.mounted) return false;

  try {
    await StatusRepository.requestStatusAccess(business: business);
    return true;
  } on PlatformException catch (e) {
    if (context.mounted && e.code != 'ACCESS_DENIED') {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    }
    return false;
  }
}
