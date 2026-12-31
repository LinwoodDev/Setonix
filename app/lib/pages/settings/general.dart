import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:setonix/api/open.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/pages/settings/intro.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

final generalSettingsPage = SettingsLeapPage<SetonixSettings>(
  displayName: (context) => AppLocalizations.of(context).general,
  icon: PhosphorIconsLight.gear,
  sections: {
    'update': SettingsLeapSection(
      displayName: (context) => AppLocalizations.of(context).update,
      settings: [
        SettingsLeapCustomSetting(
          id: 'currentVersion',
          displayName: (context) => AppLocalizations.of(context).currentVersion,
          builder: (context, state) => FutureBuilder(
            future: PackageInfo.fromPlatform(),
            builder: (context, snapshot) => _versionTile(
              context,
              AppLocalizations.of(context).currentVersion,
              snapshot.data?.version,
            ),
          ),
        ),
        SettingsLeapCustomSetting(
          id: 'checkForUpdates',
          displayName: (context) =>
              AppLocalizations.of(context).checkForUpdates,
          descriptionBuilder: (context) =>
              AppLocalizations.of(context).checkForUpdatesWarning,
          enabled: (context, state) => !kIsWeb,
          builder: (context, state) => const _UpdateCheckSetting(),
        ),
      ],
    ),
    'community': SettingsLeapSection(
      settings: [
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).showIntro,
          icon: PhosphorIconsLight.info,
          onTap: (context) => showDialog<void>(
            context: context,
            builder: (context) => const IntroDialog(),
          ),
        ),
        _link(
          (context) => AppLocalizations.of(context).documentation,
          PhosphorIconsLight.article,
          'https://setonix.linwood.dev',
        ),
        SettingsLeapActionSetting(
          displayName: (context) => AppLocalizations.of(context).releaseNotes,
          icon: PhosphorIconsLight.flag,
          onTap: (context) => openReleaseNotes(),
        ),
        for (final service in ['Matrix', 'Discord'])
          _link(
            (context) => service,
            PhosphorIconsLight.users,
            'https://go.linwood.dev/${service.toLowerCase()}',
          ),
        _link(
          (context) => AppLocalizations.of(context).source,
          PhosphorIconsLight.code,
          'https://go.linwood.dev/setonix/source',
        ),
        _link(
          (context) => AppLocalizations.of(context).changelog,
          PhosphorIconsLight.arrowCounterClockwise,
          'https://setonix.linwood.dev/changelog',
        ),
      ],
    ),
    'legal': SettingsLeapSection(
      settings: [
        _link(
          (context) => AppLocalizations.of(context).license,
          PhosphorIconsLight.stack,
          'https://go.linwood.dev/setonix/license',
        ),
        _link(
          (context) => AppLocalizations.of(context).imprint,
          PhosphorIconsLight.identificationCard,
          'https://go.linwood.dev/imprint',
        ),
        _link(
          (context) => AppLocalizations.of(context).privacypolicy,
          PhosphorIconsLight.shield,
          'https://setonix.linwood.dev/privacypolicy',
        ),
        SettingsLeapActionSetting(
          displayName: (context) =>
              AppLocalizations.of(context).thirdPartyLicenses,
          icon: PhosphorIconsLight.file,
          onTap: (context) => showLicensePage(context: context),
        ),
      ],
    ),
  },
);

SettingsLeapActionSetting<SetonixSettings> _link(
  SettingsLeapDisplayName displayName,
  IconData icon,
  String url,
) => SettingsLeapActionSetting(
  displayName: displayName,
  icon: icon,
  onTap: (context) => launchUrl(Uri.parse(url), mode: .externalApplication),
);

Widget _versionTile(BuildContext context, String label, String? version) =>
    ListTile(
      title: Text(label),
      subtitle: Text(version ?? '?'),
      onTap: version == null ? null : () => saveToClipboard(context, version),
    );

typedef _Versions = ({
  String current,
  String stable,
  String nightly,
  bool isNightly,
});

class _UpdateCheckSetting extends StatefulWidget {
  const _UpdateCheckSetting();

  @override
  State<_UpdateCheckSetting> createState() => _UpdateCheckSettingState();
}

class _UpdateCheckSettingState extends State<_UpdateCheckSetting> {
  Future<_Versions>? _versions;

  Future<_Versions> _fetchVersions() async {
    final current = (await PackageInfo.fromPlatform()).version;
    final body = await http.read(Uri.https('setonix.linwood.dev', 'meta.json'));
    final versions = jsonDecode(body)['version'] as Map<String, dynamic>;
    return (
      current: current,
      stable: versions['stable'] as String? ?? '?',
      nightly: versions['nightly'] as String? ?? '?',
      isNightly: [
        'nightly',
        'develop',
        'main',
      ].any((key) => versions[key] == current),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FutureBuilder(
      future: _versions,
      builder: (context, snapshot) {
        if (snapshot.connectionState == .waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final versions = snapshot.data;
        if (versions == null) {
          return ListTile(
            title: Text(loc.checkForUpdates),
            subtitle: Text(
              snapshot.hasError
                  ? '${loc.error}: ${snapshot.error}'
                  : loc.checkForUpdatesWarning,
            ),
            onTap: () => setState(() => _versions = _fetchVersions()),
          );
        }
        return Column(
          children: [
            _versionTile(context, loc.stable, versions.stable),
            _versionTile(context, loc.nightly, versions.nightly),
            const Divider(),
            if (versions.current == versions.stable)
              ListTile(title: Text(loc.usingLatestStable))
            else if (versions.isNightly)
              ListTile(title: Text(loc.usingLatestNightly))
            else if (versions.stable == '?' || versions.nightly == '?')
              ListTile(title: Text(loc.error))
            else
              ListTile(
                title: Text(loc.updateAvailable),
                subtitle: Text(loc.updateNow),
                leading: const PhosphorIcon(PhosphorIconsLight.arrowRight),
                onTap: () => launchUrl(
                  Uri.https('setonix.linwood.dev', 'downloads'),
                  mode: .externalApplication,
                ),
              ),
          ],
        );
      },
    );
  }
}
