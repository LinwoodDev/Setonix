import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lw_file_system/lw_file_system.dart';
import 'package:setonix/helpers/game_mode.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

/// Quick games use normal, resumable worlds. Starting again never replaces
/// an earlier deal or a manually named game.
Future<void> startQuickGame(
  BuildContext context,
  PackItem<GameMode>? mode, {
  bool closeDialog = false,
}) async {
  try {
    final name = getGameModeLabel(context, mode);
    final packs = {kCorePackId};
    if (mode != null && mode.namespace != kCorePackId) {
      final installed = await context.read<SetonixFileSystem>().getPacks();
      packs.addAll(installed.map((p) => p.identifier));
    }
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    await saveAndPlay(
      context,
      mode == null
          ? createSandbox(packs.toList())
          : SetonixData.fromMode(mode, packs: packs),
      name: name,
      automaticName: true,
      closeDialog: closeDialog,
    );
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }
}

SetonixData createSandbox(List<String> packs) {
  final data = SetonixData.empty().setInfo(GameInfo(packs: packs));
  if (!packs.contains(kCorePackId)) return data;
  return data.setTable(
    GameTable(background: ItemLocation(kCorePackId, 'grid')),
  );
}

Future<void> saveAndPlay(
  BuildContext context,
  SetonixData data, {
  required String name,
  String description = '',
  bool closeDialog = false,
  bool automaticName = false,
}) async {
  final worlds = context.read<SetonixFileSystem>().worldSystem;
  if (automaticName) {
    // Pack authors supply the translated label. Keep it a single filename.
    final label = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'[. ]+$'), '');
    final base = label.isEmpty ? AppLocalizations.of(context).game : label;
    await worlds.initialize();
    final key = await worlds.findAvailableKey('/$base');
    name = AssetLocation(path: key).pathWithoutLeadingSlash;
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
  }
  final path = await worlds.createFile(
    name,
    data.setMetadata(
      FileMetadata(
        name: name,
        description: description,
        type: SetonixFileType.game,
      ),
    ),
  );
  if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
  final router = GoRouter.of(context);
  if (closeDialog) Navigator.of(context).pop(true);
  router.goNamed(
    'game',
    pathParameters: {'name': AssetLocation(path: path).pathWithoutLeadingSlash},
  );
}
