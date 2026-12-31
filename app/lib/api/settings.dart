import 'package:material_ui/material_ui.dart';
import 'package:settings_leap/settings_leap.dart';

import '../pages/settings/home.dart';

Future<void> openSettings(BuildContext context) => showSettingsLeapDialog<void>(
  context: context,
  child: buildSettingsView(isDialog: true),
);
