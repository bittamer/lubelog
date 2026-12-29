import 'package:flutter/widgets.dart';

import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../core/l10n/generated/strings.dart';

class CareScreen extends StatelessWidget {
  const CareScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return EmptyDestination(
      title: strings.care,
      icon: SignalIcons.care,
      heading: strings.careEmptyTitle,
      text: strings.careEmpty,
    );
  }
}
