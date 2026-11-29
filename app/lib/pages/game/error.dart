import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/pages/home/background.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix_api/setonix_api.dart';
import 'package:url_launcher/url_launcher_string.dart';

class SavedGameNotFound implements Exception {
  final String name;

  const SavedGameNotFound(this.name);
}

class GameErrorView extends StatelessWidget {
  final MultiplayerDisconnectedState state;
  final VoidCallback onReconnect;
  final Future<void> Function() onHome;

  const GameErrorView({
    super.key,
    required this.state,
    required this.onReconnect,
    required this.onHome,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = state.error;
    final loc = AppLocalizations.of(context);
    final savedGameMissing = error is SavedGameNotFound;
    var message = loc.disconnectedMessage;
    List<Widget> content = [];
    if (error is SavedGameNotFound) {
      message = loc.savedGameNotFound(error.name);
    } else if (error is FatalServerEventError) {
      message = switch (error) {
        InvalidPacksError() => AppLocalizations.of(context).invalidPacks,
        AuthenticationOriginError() => AppLocalizations.of(
          context,
        ).authenticationOriginMismatch,
      };
      content = switch (error) {
        InvalidPacksError() => [
          _PacksGameErrorView(
            error: error,
            onReconnect: onReconnect,
            onHome: onHome,
          ),
        ],
        AuthenticationOriginError() => const [],
      };
    } else if (error is IncompatibleProtocolException) {
      message = error.serverVersions.isEmpty
          ? AppLocalizations.of(context).serverProtocolUnavailable
          : AppLocalizations.of(context).protocolMismatchMessage(
              error.clientVersions.join(', '),
              error.serverVersions.join(', '),
            );
    } else if (error is KickMessage) {
      final link = error.link;
      var response = error.message;
      if (response?.isEmpty ?? true) {
        message = switch (error.reason) {
          KickReason.kick => AppLocalizations.of(context).kicked,
          KickReason.ban => AppLocalizations.of(context).banned,
          KickReason.notWhitelisted => AppLocalizations.of(
            context,
          ).notWhitelisted,
          KickReason.notRegistered => AppLocalizations.of(
            context,
          ).notRegistered,
          KickReason.challengeFailed => AppLocalizations.of(
            context,
          ).challengeFailed,
          _ => AppLocalizations.of(context).disconnectedMessage,
        };
      } else {
        message = response!;
      }
      content = [
        if (link != null)
          ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: LeapBreakpoints.compact,
            ),
            child: TextFormField(
              initialValue: link,
              readOnly: true,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context).link,
                filled: true,
                suffixIcon: IconButton(
                  icon: const Icon(PhosphorIconsLight.paperPlaneRight),
                  onPressed: () => launchUrlString(
                    link,
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
            ),
          ),
      ];
    }
    return Scaffold(
      body: Stack(
        alignment: Alignment.center,
        children: [
          const DotsBackground(),
          Card(
            child: Container(
              constraints: const BoxConstraints(
                maxWidth: LeapBreakpoints.expanded,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      savedGameMissing ? loc.error : loc.disconnected,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall,
                    ),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                    if (content.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      ...content,
                    ],
                    const SizedBox(height: 16),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!savedGameMissing) ...[
                          FilledButton(
                            onPressed: onReconnect,
                            child: Text(loc.reconnect),
                          ),
                          const SizedBox(width: 8),
                        ],
                        ElevatedButton(
                          onPressed: onHome,
                          child: Text(AppLocalizations.of(context).home),
                        ),
                      ],
                    ),
                    if (error != null &&
                        error is! KickMessage &&
                        !savedGameMissing) ...[
                      const SizedBox(height: 16),
                      Text(error.toString()),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PacksGameErrorView extends StatefulWidget {
  final InvalidPacksError error;
  final VoidCallback onReconnect;
  final Future<void> Function() onHome;

  const _PacksGameErrorView({
    required this.error,
    required this.onReconnect,
    required this.onHome,
  });

  @override
  State<_PacksGameErrorView> createState() => _PacksGameErrorViewState();
}

class _PacksGameErrorViewState extends State<_PacksGameErrorView> {
  final List<int> _selectedUrls = [];
  final List<int> _excludedPacks = [];
  bool _currentlyDownloading = false;
  late final List<SignatureMetadata> _packs;

  @override
  void initState() {
    super.initState();
    _packs = widget.error.signature
        .where((e) => !widget.error.expected.any((f) => f.supports(e)))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _packs.length,
          itemBuilder: (context, index) {
            final pack = _packs[index];
            final currentDownloadUrl = pack.downloadUrls.elementAtOrNull(
              _selectedUrls.elementAtOrNull(index) ?? 0,
            );
            return CheckboxListTile(
              value: !_excludedPacks.contains(index),
              onChanged: (value) {
                setState(() {
                  if (value == true) {
                    _excludedPacks.remove(index);
                  } else {
                    _excludedPacks.add(index);
                  }
                });
              },
              title: Text(pack.metadata.name),
              subtitle: currentDownloadUrl != null
                  ? Text(currentDownloadUrl)
                  : Text(
                      AppLocalizations.of(context).noDownloadAvailable,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
              secondary: IconButton(
                onPressed: () => showLeapBottomSheet(
                  context: context,
                  titleBuilder: (context) => Text(pack.metadata.name),
                  childrenBuilder: (context) => [
                    for (var i = 0; i < pack.downloadUrls.length; i++)
                      ListTile(
                        title: Text(pack.downloadUrls[i]),
                        onTap: () {
                          setState(() {
                            _selectedUrls[index] = i;
                          });
                          Navigator.of(context).pop();
                        },
                      ),
                  ],
                ),
                icon: Icon(PhosphorIconsLight.fadersHorizontal),
              ),
            );
          },
        ),
        Wrap(
          children: [
            if (_packs.any((e) => e.downloadUrls.isNotEmpty))
              FilledButton(
                onPressed: _currentlyDownloading ? null : _download,
                child: Text(
                  _excludedPacks.isEmpty
                      ? AppLocalizations.of(context).downloadAll
                      : AppLocalizations.of(context).downloadSelected,
                ),
              ),
          ],
        ),
      ],
    );
  }

  void _download() async {
    final context = this.context;
    setState(() {
      _currentlyDownloading = true;
    });
    final fileSystem = context.read<SetonixFileSystem>();
    final fetched = _packs
        .asMap()
        .entries
        .where(
          (e) =>
              !_excludedPacks.contains(e.key) &&
              e.value.downloadUrls.isNotEmpty,
        )
        .toList();
    final results = await Future.wait(
      fetched.map(
        (e) => fileSystem.downloadPack(
          e.value.downloadUrls[_selectedUrls.elementAtOrNull(e.key) ?? 0],
          e.value.id,
        ),
      ),
    );
    final success = results.every((e) => e.isSuccess);
    if (!context.mounted) return;
    setState(() {
      _currentlyDownloading = false;
    });
    if (success) {
      await context.read<WorldBloc>().state.assetManager.loadPacks();
      if (!context.mounted) return;
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(AppLocalizations.of(context).downloadSuccess),
          content: Text(AppLocalizations.of(context).downloadSuccessMessage),
          actions: [
            ElevatedButton(
              onPressed: () async {
                Navigator.of(context).pop();
                widget.onReconnect();
              },
              child: Text(AppLocalizations.of(context).reconnect),
            ),
            TextButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await widget.onHome();
              },
              child: Text(AppLocalizations.of(context).home),
            ),
          ],
        ),
      );
    } else {
      // Combine packs with result
      final failed = fetched
          .mapIndexed(
            (i, e) => (
              metadata: e.value.metadata,
              id: e.value.id,
              result: results[i],
            ),
          )
          .where((e) => e.result != PackDownloadResult.success)
          .toList();
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(AppLocalizations.of(context).downloadFailed),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(AppLocalizations.of(context).downloadFailedMessage),
              const SizedBox(height: 8),
              for (final details in failed)
                ListTile(
                  title: Text('${details.metadata.name} (${details.id})'),
                  subtitle: Text(switch (details.result) {
                    PackDownloadResult.invalidUri => AppLocalizations.of(
                      context,
                    ).invalidUri,
                    PackDownloadResult.downloadFailed => AppLocalizations.of(
                      context,
                    ).downloadFailed,
                    PackDownloadResult.invalidIdentifier => AppLocalizations.of(
                      context,
                    ).invalidIdentifier,
                    _ => '',
                  }),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text(AppLocalizations.of(context).close),
            ),
          ],
        ),
      );
    }
  }
}
