import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings_leap/settings_leap.dart';
import 'package:setonix/bloc/settings.dart';
import 'package:setonix/pages/home/accounts.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';

import 'data.dart';
import 'general.dart';
import 'input.dart';
import 'personalization.dart';
import 'servers.dart';

final settingsTree = SettingsLeapTree<SetonixSettings>({
  'general': generalSettingsPage,
  if (!kIsWeb) 'data': dataSettingsPage,
  'personalization': personalizationSettingsPage,
  'inputs': inputsSettingsPage,
  'servers': serversSettingsPage,
}, appBarBuilder: settingsLeapWindowAppBar<SettingsCubit, SetonixSettings>);

Widget buildSettingsView({bool isDialog = false}) =>
    BlocBuilder<SettingsCubit, SetonixSettings>(
      builder: (context, state) => SettingsLeapView(
        tree: settingsTree,
        state: state,
        title: (context) => AppLocalizations.of(context).settings,
        searchHint: (context) => AppLocalizations.of(context).search,
        isDialog: isDialog,
        onOpenPage: isDialog
            ? null
            : (context, id, page, focusedId) => context.go(
                '/settings/${settingsLeapPagePath(id)}',
                extra: focusedId,
              ),
      ),
    );

final settingsRoute = GoRoute(
  path: '/settings',
  builder: (context, state) => Scaffold(
    appBar: WindowTitleBar<SettingsCubit, SetonixSettings>(
      title: Text(AppLocalizations.of(context).settings),
    ),
    body: buildSettingsView(),
  ),
  routes: [
    for (final id in settingsTree.pageIds)
      GoRoute(
        path: settingsLeapPagePath(id),
        builder: (context, route) =>
            BlocBuilder<SettingsCubit, SetonixSettings>(
              builder: (context, state) => SettingsLeapGeneratedPage(
                page: settingsTree.pageById(id)!,
                pageId: id,
                state: state,
                focusedId: route.extra as String?,
                appBarBuilder: settingsTree.appBarBuilder,
              ),
            ),
      ),
    GoRoute(
      path: 'accounts',
      builder: (context, state) => const AccountsDialog(),
    ),
  ],
);
