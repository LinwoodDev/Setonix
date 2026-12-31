import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix/theme.dart';

final personalizationSettingsPage = SettingsLeapPage<SetonixSettings>(
  displayName: (context) => AppLocalizations.of(context).personalization,
  icon: PhosphorIconsLight.monitor,
  sections: {
    'appearance': SettingsLeapSection(
      settings: [
        SettingsLeapEnumSetting(
          id: 'theme',
          displayName: (context) => AppLocalizations.of(context).theme,
          icon: PhosphorIconsLight.eye,
          values: ThemeMode.values,
          read: (state) => state.theme,
          write: (context, value) =>
              context.read<SettingsCubit>().changeTheme(value),
          valueLabel: (context, value) => switch (value) {
            .system => AppLocalizations.of(context).systemTheme,
            .light => AppLocalizations.of(context).lightTheme,
            .dark => AppLocalizations.of(context).darkTheme,
          },
          valueLeadingBuilder: (context, value) => PhosphorIcon(switch (value) {
            .system => PhosphorIconsLight.power,
            .light => PhosphorIconsLight.sun,
            .dark => PhosphorIconsLight.moon,
          }),
        ),
        SettingsLeapListSetting<SetonixSettings, String>(
          id: 'design',
          displayName: (context) => AppLocalizations.of(context).design,
          icon: PhosphorIconsLight.palette,
          options: [
            for (final design in ['', ...getThemes()])
              SettingsLeapOption(
                id: design.isEmpty ? 'system' : design,
                value: design,
                displayName: (context) => design.isEmpty
                    ? AppLocalizations.of(context).systemTheme
                    : design,
                leadingBuilder: (context) =>
                    ThemeBox(theme: getThemeData(design, false)),
              ),
          ],
          read: (state) => state.design,
          write: (context, value) =>
              context.read<SettingsCubit>().changeDesign(value),
        ),
        SettingsLeapCustomSetting(
          id: 'locale',
          displayName: (context) => AppLocalizations.of(context).locale,
          builder: (context, state) => ListTile(
            leading: const PhosphorIcon(PhosphorIconsLight.translate),
            title: Text(AppLocalizations.of(context).locale),
            subtitle: Text(AppLocalizations.of(context).comingSoon),
          ),
        ),
        SettingsLeapEnumSetting(
          id: 'density',
          displayName: (context) => AppLocalizations.of(context).density,
          icon: PhosphorIconsLight.gridNine,
          values: ThemeDensity.values,
          read: (state) => state.density,
          write: (context, value) =>
              context.read<SettingsCubit>().changeDensity(value),
          valueLabel: (context, value) => switch (value) {
            .system => AppLocalizations.of(context).systemTheme,
            .maximize => LeapLocalizations.of(context).maximize,
            .desktop => AppLocalizations.of(context).desktop,
            .compact => AppLocalizations.of(context).compact,
            .standard => AppLocalizations.of(context).standard,
            .comfortable => AppLocalizations.of(context).comfortable,
          },
        ),
        SettingsLeapBoolSetting(
          id: 'highContrast',
          displayName: (context) => AppLocalizations.of(context).highContrast,
          icon: PhosphorIconsLight.circleHalf,
          read: (state) => state.highContrast,
          write: (context, value) =>
              context.read<SettingsCubit>().changeHighContrast(value),
        ),
        SettingsLeapBoolSetting(
          id: 'nativeTitleBar',
          displayName: (context) => AppLocalizations.of(context).nativeTitleBar,
          icon: PhosphorIconsLight.appWindow,
          enabled: (context, state) =>
              !kIsWeb &&
              (defaultTargetPlatform == TargetPlatform.windows ||
                  defaultTargetPlatform == TargetPlatform.linux),
          read: (state) => state.nativeTitleBar,
          write: (context, value) =>
              context.read<SettingsCubit>().changeNativeTitleBar(value),
        ),
      ],
    ),
    'cards': SettingsLeapSection(
      settings: [
        SettingsLeapBoolSetting(
          id: 'stackedCards',
          displayName: (context) => AppLocalizations.of(context).stackedCards,
          icon: PhosphorIconsLight.stack,
          read: (state) => state.stackedCards,
          write: (context, value) =>
              context.read<SettingsCubit>().changeStackedCards(value),
        ),
      ],
    ),
  },
);
