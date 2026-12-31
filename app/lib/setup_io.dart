import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:material_leap/material_leap.dart';
import 'package:setonix/main.dart';
import 'package:window_manager/window_manager.dart';

import 'bloc/settings.dart';
import 'setup.dart' as general_setup;

Future<void> setup(SettingsCubit settingsCubit) async {
  setupFullScreen();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    final window = WindowManager.instance.getCurrent();
    window?.minimumSize = const Size(420, 300).toNative();
    window?.title = applicationName;
    window?.dispose();
    await settingsCubit.setNativeTitleBar();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final window = WindowManager.instance.getCurrent();
      window?.show();
      window?.focus();
      window?.dispose();
    });
    await general_setup.setup(settingsCubit);
  }
}
