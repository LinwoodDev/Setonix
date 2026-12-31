import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lw_sysapi/lw_sysapi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';

final dataSettingsPage = SettingsLeapPage<SetonixSettings>(
  displayName: (context) => AppLocalizations.of(context).data,
  icon: PhosphorIconsLight.database,
  sections: {
    'storage': SettingsLeapSection(
      settings: [
        SettingsLeapCustomSetting(
          id: 'dataDirectory',
          displayName: (context) => AppLocalizations.of(context).dataDirectory,
          builder: _buildDataDirectory,
        ),
        SettingsLeapActionSetting(
          id: 'export',
          displayName: (context) => AppLocalizations.of(context).export,
          icon: PhosphorIconsLight.export,
          onTap: _exportWorlds,
        ),
      ],
    ),
  },
);

Widget _buildDataDirectory(BuildContext context, SetonixSettings state) {
  final l10n = AppLocalizations.of(context);
  final path = state.dataDirectory;
  return ListTile(
    leading: const PhosphorIcon(PhosphorIconsLight.folder),
    title: Text(l10n.dataDirectory),
    subtitle: Text(path.isEmpty ? l10n.defaultPath : path),
    trailing: path.isEmpty
        ? null
        : IconButton(
            icon: const PhosphorIcon(PhosphorIconsLight.clockClockwise),
            tooltip: l10n.defaultPath,
            onPressed: () => _changeDataDirectory(context, reset: true),
          ),
    onTap: () => _changeDataDirectory(context),
  );
}

Future<void> _changeDataDirectory(
  BuildContext context, {
  bool reset = false,
}) async {
  final settings = context.read<SettingsCubit>();
  final worlds = context.read<SetonixFileSystem>().worldSystem;
  try {
    // pickDirectory can return an Android content URI. Moving requires a path.
    // ignore: deprecated_member_use
    final path = reset ? '' : await FilePicker.getDirectoryPath();
    if (path == null || !context.mounted) return;
    if (await worlds.moveAbsolute(settings.state.dataDirectory, path)) {
      await settings.changeDataDirectory(path);
    }
  } catch (error) {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).error),
        content: Text(error.toString()),
      ),
    );
  }
}

Future<void> _exportWorlds(BuildContext context) async {
  final worlds = context.read<SetonixFileSystem>().worldSystem;
  final archive = Archive();
  for (final key in await worlds.getKeys()) {
    final entity = await worlds.fileSystem.getFile(key);
    if (entity == null) continue;
    archive.addFile(ArchiveFile('$key.stnx', entity.length, entity));
  }
  if (!context.mounted) return;
  await exportFile(
    context: context,
    bytes: ZipEncoder().encodeBytes(archive),
    fileExtension: 'zip',
    mimeType: 'application/zip',
    uniformTypeIdentifier: 'public.zip-archive',
    fileName: 'output',
    label: AppLocalizations.of(context).export,
  );
}
