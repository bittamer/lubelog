import 'package:flutter/widgets.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../core/l10n/generated/strings.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return EmptyDestination(
      title: strings.history,
      icon: SignalIcons.history,
      heading: strings.historyEmptyTitle,
      text: strings.historyEmpty,
    );
  }
}
