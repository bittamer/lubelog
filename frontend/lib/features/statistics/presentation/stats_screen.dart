import 'package:flutter/widgets.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../core/l10n/generated/strings.dart';

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return EmptyDestination(
      title: strings.stats,
      icon: SignalIcons.stats,
      heading: strings.statsEmptyTitle,
      text: strings.statsEmpty,
    );
  }
}
