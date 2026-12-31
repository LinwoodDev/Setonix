import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';

final serversSettingsPage = SettingsLeapPage<SetonixSettings>(
  displayName: (context) => AppLocalizations.of(context).serverLists,
  icon: PhosphorIconsLight.list,
  sections: {
    'manage': SettingsLeapSection(
      settings: [
        SettingsLeapActionSetting(
          id: 'addServerList',
          displayName: (context) => AppLocalizations.of(context).addServerList,
          icon: PhosphorIconsLight.plus,
          onTap: _addServerList,
        ),
        SettingsLeapActionSetting(
          id: 'loadDefaultServerList',
          displayName: (context) =>
              AppLocalizations.of(context).loadDefaultServerList,
          icon: PhosphorIconsLight.clockCounterClockwise,
          onTap: _loadDefaultServerList,
        ),
      ],
    ),
    'lists': SettingsLeapSection(
      builder: (context, state, _) => state.serverList.isEmpty
          ? Center(
              child: Text(
                AppLocalizations.of(context).noServerLists,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            )
          : Column(
              children: [
                for (final server in state.serverList)
                  _serverListTile(context, server),
              ],
            ),
    ),
  },
);

Widget _serverListTile(BuildContext context, String server) {
  void deleteServer() =>
      context.read<SettingsCubit>().removeServerFromList(server);

  return Dismissible(
    key: Key(server),
    onDismissed: (_) => deleteServer(),
    child: ContextRegion(
      builder: (context, button, controller) =>
          ListTile(title: Text(server), trailing: button),
      menuChildren: [
        MenuItemButton(
          leadingIcon: const PhosphorIcon(PhosphorIconsLight.trash),
          onPressed: deleteServer,
          child: Text(AppLocalizations.of(context).delete),
        ),
      ],
    ),
  );
}

Future<void> _loadDefaultServerList(BuildContext context) async {
  final settings = context.read<SettingsCubit>();
  final loc = AppLocalizations.of(context);
  final reset = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(loc.loadDefaultServerList),
      content: Text(loc.loadDefaultServerListDescription),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(loc.cancel),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(loc.reset),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(loc.confirm),
        ),
      ],
    ),
  );
  if (reset != null) {
    await settings.addServersToList(getDefaultServerList(), reset);
  }
}

Future<void> _addServerList(BuildContext context) async {
  final settings = context.read<SettingsCubit>();
  final loc = AppLocalizations.of(context);
  final address = await showDialog<String>(
    context: context,
    builder: (context) => NameDialog(
      title: loc.addServerList,
      hint: 'https://example.com/servers.json',
      button: loc.add,
      validator: (_) =>
          (value) => _parseServerListUrl(value ?? '') == null
          ? loc.invalidServerListUrl
          : null,
    ),
  );
  if (address == null) return;
  final uri = _parseServerListUrl(address);
  if (uri != null) await settings.addServerToList(uri.toString());
}

Uri? _parseServerListUrl(String value) {
  var address = value.trim();
  if (address.isEmpty || RegExp(r'\s').hasMatch(address)) return null;
  if (address.startsWith('//')) address = 'https:$address';
  var uri = Uri.tryParse(address);
  if (uri == null) return null;
  if (!uri.hasScheme || RegExp(r'^[^/?#:]+:\d+(?:[/?#]|$)').hasMatch(address)) {
    uri = Uri.tryParse('https://$address');
  }
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  return uri;
}
