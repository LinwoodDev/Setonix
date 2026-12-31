import 'package:material_leap/material_leap.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swamp_api/swamp_api.dart';
import 'package:setonix/src/generated/i18n/app_localizations.dart';

Future<SwampAccessToken?> showSwampJoinTokenDialog(
  BuildContext context,
  Uri address, {
  String? savedToken,
}) {
  final form = GlobalKey<FormState>();
  var value = savedToken ?? '';
  var remember = savedToken != null;
  final server = normalizeSwampAddress(address);
  return showDialog<SwampAccessToken>(
    context: context,
    builder: (context) {
      final loc = AppLocalizations.of(context);
      void submit() {
        if (form.currentState!.validate()) {
          Navigator.pop(context, (value: value, remember: remember));
        }
      }

      return AlertDialog(
        title: Text(loc.swampTokenRequired),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${server.scheme}://${server.authority}${server.path}'),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: value,
                autofocus: true,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.go,
                decoration: InputDecoration(
                  labelText: loc.swampAccessToken,
                  filled: true,
                ),
                onChanged: (text) => value = text,
                onFieldSubmitted: (_) => submit(),
                validator: (text) => (text?.isEmpty ?? true)
                    ? LeapLocalizations.of(context).shouldNotEmpty
                    : null,
              ),
              StatefulBuilder(
                builder: (context, setState) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(loc.swampRememberToken),
                  value: remember,
                  onChanged: (checked) =>
                      setState(() => remember = checked ?? false),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(loc.cancel),
          ),
          FilledButton(onPressed: submit, child: Text(loc.connect)),
        ],
      );
    },
  );
}
