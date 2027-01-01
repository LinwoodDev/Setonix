import 'package:flutter/widgets.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

String getGameModeLabel(BuildContext context, PackItem<GameMode>? mode) {
  if (mode == null) return AppLocalizations.of(context).sandbox;
  final translations = mode.pack.getTranslationsStore(
    getLocale: () => Localizations.localeOf(context).languageCode,
  );
  return translations.getModeTranslation(mode.id).name;
}

/// The file system adds " (1)", " (2)", etc. when a title is already taken.
/// A custom name that merely starts with the mode label stays distinct.
String? gameModeNameSuffix(String name, String modeLabel) {
  final title = name.trim();
  final label = modeLabel.trim();
  if (label.isEmpty || !title.startsWith(label)) return null;
  final suffix = title.substring(label.length);
  return suffix.isEmpty || RegExp(r'^ \([1-9]\d*\)$').hasMatch(suffix)
      ? suffix
      : null;
}

/// Read each pack's translations once, before sorting the translated titles.
List<({PackItem<GameMode> mode, String label, String? description})>
gameModeChoices(BuildContext context, Iterable<PackItem<GameMode>> modes) {
  final locale = Localizations.localeOf(context).languageCode;
  final stores = <SetonixData, TranslationsStore>{};
  return modes.map((mode) {
    final store = stores.putIfAbsent(mode.pack, mode.pack.getTranslationsStore);
    final translation = store.getModeTranslation(mode.id, locale);
    final description = translation.description?.trim();
    return (
      mode: mode,
      label: translation.name,
      description: description == null || description.isEmpty
          ? null
          : description,
    );
  }).toList()..sort((a, b) => a.label.compareTo(b.label));
}
