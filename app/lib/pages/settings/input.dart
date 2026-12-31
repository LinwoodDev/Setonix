import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';

final inputsSettingsPage = SettingsLeapPage<SetonixSettings>(
  displayName: (context) => AppLocalizations.of(context).inputs,
  icon: PhosphorIconsLight.keyboard,
  sections: {
    'sensitivity': SettingsLeapSection(
      displayName: (context) => AppLocalizations.of(context).sensitivity,
      settings: [
        SettingsLeapSliderSetting(
          id: 'scrollSensitivity',
          displayName: (context) => AppLocalizations.of(context).scroll,
          descriptionBuilder: (context) =>
              AppLocalizations.of(context).sensitivityHint,
          min: 10,
          max: 1000,
          defaultValue: 100,
          fractionDigits: 0,
          read: (state) => state.scrollSensitivity * 100,
          // The slider tracks the drag locally. Persist only the final value.
          write: (_, _) {},
          onChangeEnd: (context, value) => context
              .read<SettingsCubit>()
              .changeScrollSensitivity(value / 100),
        ),
      ],
    ),
  },
);
