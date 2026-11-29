import 'package:flutter/material.dart';

import '../core/l10n.dart';
import '../widgets/sheets.dart';

/// Profile > Settings > Language. Switching applies instantly across the app.
class LanguageSettingsScreen extends StatelessWidget {
  const LanguageSettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.tr('language'))),
        body: ListView(children: [
          const LanguageList(),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(context.tr('language_note'), style: Theme.of(context).textTheme.bodySmall),
          ),
        ]),
      );
}
