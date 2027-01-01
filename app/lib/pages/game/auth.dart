import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_leap/material_leap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:setonix/bloc/multiplayer.dart';
import 'package:setonix/bloc/world/bloc.dart';
import 'package:setonix/bloc/world/state.dart';
import 'package:setonix/pages/home/accounts.dart';
import 'package:setonix/services/file_system.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:setonix_api/setonix_api.dart';

class AuthGameView extends StatefulWidget {
  const AuthGameView({super.key});

  @override
  State<AuthGameView> createState() => _AuthGameViewState();
}

class _AuthGameViewState extends State<AuthGameView> {
  late final SetonixFileSystem _fileSystem;
  Future<List<SetonixAccount>>? _keysFuture;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _fileSystem = context.read<SetonixFileSystem>();
    _buildKeysFuture();
  }

  void _buildKeysFuture() {
    _keysFuture = _fileSystem.getAccounts();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<WorldBloc, ClientWorldState>(
      buildWhen: (previous, current) =>
          previous.world.authRequest != current.world.authRequest,
      listenWhen: (previous, current) =>
          previous.world.authRequest != current.world.authRequest,
      listener: (context, state) {
        setState(() {
          _isLoading = false;
        });
      },
      builder: (context, state) {
        final authRequest = state.world.authRequest;
        if (authRequest == null) {
          return const SizedBox.shrink();
        }
        final multiplayer = state.multiplayer.state;
        final identity = multiplayer is MultiplayerConnectedState
            ? multiplayer.serverIdentity
            : null;
        return Stack(
          alignment: Alignment.center,
          children: [
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
              child: Container(color: Colors.black.withValues(alpha: 0.5)),
            ),
            ResponsiveAlertDialog(
              title: Text(AppLocalizations.of(context).authenticate),
              constraints: BoxConstraints(maxWidth: LeapBreakpoints.compact),
              headerActions: [
                IconButton(
                  icon: const Icon(PhosphorIconsLight.gear),
                  onPressed: () async {
                    await showDialog(
                      context: context,
                      builder: (context) => AccountsDialog(),
                    );
                    setState(() {
                      _buildKeysFuture();
                    });
                  },
                ),
              ],
              content: _isLoading
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        const SizedBox(height: 16.0),
                        Text(AppLocalizations.of(context).authenticateLoading),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          AppLocalizations.of(context).authenticateDescription,
                        ),
                        if (identity != null && identity.startsWith('wss://'))
                          Text(
                            identity,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        Text(
                          AppLocalizations.of(context).authenticateRequired,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: Colors.red),
                        ),
                        const SizedBox(height: 16.0),
                        Flexible(
                          child: FutureBuilder<List<SetonixAccount>>(
                            future: _keysFuture,
                            builder: (context, snapshot) {
                              if (snapshot.connectionState ==
                                  ConnectionState.waiting) {
                                return const Padding(
                                  padding: EdgeInsets.all(16.0),
                                  child: CircularProgressIndicator(),
                                );
                              } else if (snapshot.hasError) {
                                return Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Text(
                                    AppLocalizations.of(context).error,
                                  ),
                                );
                              } else if (!snapshot.hasData ||
                                  snapshot.data!.isEmpty) {
                                return Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Text(
                                    AppLocalizations.of(context).noAccount,
                                  ),
                                );
                              } else {
                                final accounts = snapshot.data!;
                                return ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: accounts.length,
                                  itemBuilder: (context, index) {
                                    final account = accounts[index];
                                    return ListTile(
                                      title: Text(account.name.substring(1)),
                                      subtitle: Text(
                                        account.getFingerprint(
                                          pretty: true,
                                          short: true,
                                        ),
                                      ),
                                      onTap: () async {
                                        final bloc = context.read<WorldBloc>();
                                        final multiplayerState =
                                            state.multiplayer.state;
                                        if (multiplayerState
                                                is! MultiplayerConnectedState ||
                                            !multiplayerState
                                                .hasSecureAuthenticationTransport) {
                                          return;
                                        }
                                        final expectedServerId =
                                            multiplayerState.serverIdentity!;
                                        final event =
                                            await AuthenticateRequest.build(
                                              authRequest,
                                              account,
                                              state.world.id,
                                              expectedServerId,
                                            );
                                        bloc.process(event);
                                        setState(() {
                                          _isLoading = true;
                                        });
                                      },
                                    );
                                  },
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}
