part of 'dialog.dart';

class StartMultiplayerDialog extends StatefulWidget {
  const StartMultiplayerDialog({super.key});

  @override
  State<StartMultiplayerDialog> createState() => _StartMultiplayerDialogState();
}

class _StartMultiplayerDialogState extends State<StartMultiplayerDialog>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  late final _tabController = TabController(length: 2, vsync: this);
  final _webSocketPortController = TextEditingController(
    text: kDefaultPort.toString(),
  );
  late final TextEditingController _swampAddressController;
  final _swampTokenController = TextEditingController();
  bool _rememberToken = false;
  late Future<void> _pendingToken;
  int _tokenRevision = 0;
  bool _isStarting = false;
  Object? _swampError;

  @override
  void initState() {
    super.initState();
    final address =
        context.read<SettingsCubit>().state.swamps.firstOrNull ?? '';
    _swampAddressController = TextEditingController(text: address);
    _pendingToken = _loadToken(address);
  }

  Future<void> _loadToken(String address) async {
    // Typing an address or editing the token supersedes earlier lookups.
    final revision = ++_tokenRevision;
    final uri = parseSwampServerAddress(address);
    if (uri == null) return;
    final token = await swampTokenStorage.host.read(uri);
    if (!mounted || revision != _tokenRevision || token == null) return;
    setState(() {
      _swampTokenController.text = token;
      _rememberToken = true;
    });
  }

  Future<void> _start() async {
    final isSwamp = _tabController.index == 0;
    if (_isStarting || (!isSwamp && kIsWeb)) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final multiplayer = context.read<MultiplayerCubit>();
    setState(() {
      _isStarting = true;
      _swampError = null;
    });
    try {
      if (!isSwamp) {
        await multiplayer.createSocket(
          port: int.parse(_webSocketPortController.text),
        );
        return;
      }

      final address = _swampAddressController.text.trim();
      final uri = parseSwampServerAddress(address)!;
      await _pendingToken;
      if (!mounted) return;
      final settings = context.read<SettingsCubit>();
      final messenger = ScaffoldMessenger.of(context);
      final loc = AppLocalizations.of(context);
      final token = (
        value: _swampTokenController.text,
        remember: _rememberToken,
      );
      await multiplayer.createSwamp(
        uri,
        accessToken: token.value.isEmpty ? null : token.value,
      );
      // The connected view replaces this dialog as soon as the room opens.
      final saved = await swampTokenStorage.host.save(uri, token);
      if (!saved && messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(loc.swampTokenStorageFailed)),
        );
      }
      if (!settings.isClosed && address != settings.state.swamps.firstOrNull) {
        await settings.changeSwamp(address);
      }
    } catch (error) {
      _swampError = error;
    } finally {
      if (mounted) setState(() => _isStarting = false);
    }
  }

  @override
  void dispose() {
    _webSocketPortController.dispose();
    _swampAddressController.dispose();
    _swampTokenController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Widget _buildSwamp(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SingleChildScrollView(
      child: Column(
        children: [
          TextFormField(
            decoration: InputDecoration(
              labelText: loc.address,
              hintText: 'example.com',
              filled: true,
              errorMaxLines: 2,
            ),
            controller: _swampAddressController,
            enabled: !_isStarting,
            onChanged: (address) {
              _swampTokenController.clear();
              setState(() {
                _swampError = null;
                _rememberToken = false;
              });
              _pendingToken = _loadToken(address);
            },
            validator: (value) {
              if (_tabController.index != 0) return null;
              if (value == null || value.trim().isEmpty) {
                return LeapLocalizations.of(context).shouldNotEmpty;
              }
              return parseSwampServerAddress(value) == null
                  ? loc.invalidSwampServerAddress
                  : null;
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _swampTokenController,
            enabled: !_isStarting,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => _tokenRevision++,
            decoration: InputDecoration(
              labelText: loc.swampAccessToken,
              filled: true,
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(loc.swampRememberToken),
            value: _rememberToken,
            onChanged: _isStarting
                ? null
                : (value) {
                    _tokenRevision++;
                    setState(() => _rememberToken = value ?? false);
                  },
          ),
          if (_swampError != null)
            Text(
              '${loc.error}: $_swampError',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  Widget _buildWebSocket(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (kIsWeb) return Text(loc.webNotSupported);
    return SingleChildScrollView(
      child: TextFormField(
        decoration: InputDecoration(
          labelText: loc.port,
          hintText: kDefaultPort.toString(),
          filled: true,
        ),
        controller: _webSocketPortController,
        enabled: !_isStarting,
        keyboardType: TextInputType.number,
        validator: (value) {
          if (_tabController.index != 1) return null;
          if (value == null || value.isEmpty) {
            return LeapLocalizations.of(context).shouldNotEmpty;
          }
          final number = int.tryParse(value);
          if (number == null || number < 1 || number > 65535) {
            return loc.shouldANumber;
          }
          return null;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Form(
      key: _formKey,
      canPop: !_isStarting,
      child: ResponsiveAlertDialog(
        title: Text(loc.multiplayer),
        leading: IconButton.outlined(
          onPressed: _isStarting ? null : () => Navigator.pop(context),
          icon: const Icon(PhosphorIconsLight.x),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        ),
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 464),
        content: Column(
          children: [
            TabBar(
              controller: _tabController,
              tabs: [
                const Tab(text: 'Swamp', icon: Icon(PhosphorIconsLight.globe)),
                Tab(
                  text: loc.webSocket,
                  icon: const Icon(PhosphorIconsLight.wifiHigh),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [_buildSwamp(context), _buildWebSocket(context)],
              ),
            ),
          ],
        ),
        actions: [
          ListenableBuilder(
            listenable: _tabController,
            builder: (context, _) => ElevatedButton.icon(
              onPressed: _isStarting || (kIsWeb && _tabController.index == 1)
                  ? null
                  : _start,
              icon: _isStarting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(PhosphorIconsLight.play),
              label: Text(loc.start),
            ),
          ),
        ],
      ),
    );
  }
}
