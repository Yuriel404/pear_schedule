import 'package:flutter/widgets.dart';
import 'package:flutter_miuix/miuix.dart';

import 'app_dialog.dart';

Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  required String title,
}) {
  var selected = initialDate;
  return showAppDialog<DateTime>(
    context: context,
    builder: (context) => AppDialog(
      title: title,
      content: MiuixDatePicker(
        initialDate: initialDate,
        firstDate: firstDate,
        lastDate: lastDate,
        onDateChanged: (date) => selected = date,
      ),
      actions: [
        MiuixTextButton(
          '取消',
          role: MiuixActionRole.normal,
          onPressed: () => Navigator.of(context).pop(),
        ),
        MiuixTextButton(
          '确定',
          colors: MiuixButtonDefaults.buttonColorsPrimary(context),
          onPressed: () => Navigator.of(context).pop(selected),
        ),
      ],
    ),
  );
}
