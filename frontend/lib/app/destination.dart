import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/generated/strings.dart';
import 'design/icons.dart';
import 'router.dart';

/// The four places in the bar and rail, in order. Add sits between them but is not one.
enum Destination {
  home(Routes.home, SignalIcons.home),
  history(Routes.history, SignalIcons.history),
  care(Routes.care, SignalIcons.care),
  stats(Routes.stats, SignalIcons.stats);

  const Destination(this.path, this.icon);
  final String path;
  final SignalIcons icon;

  String label(Strings strings) => switch (this) {
    home => strings.home,
    history => strings.history,
    care => strings.care,
    stats => strings.stats,
  };
}

/// Where the owner was last, so leaving Settings returns there.
final destinationProvider = NotifierProvider<LastDestination, Destination>(LastDestination.new);

class LastDestination extends Notifier<Destination> {
  @override
  Destination build() {
    final delegate = ref.watch(routerProvider).routerDelegate;
    Destination? current() {
      final segments = delegate.currentConfiguration.uri.pathSegments;
      final path = '/${segments.firstOrNull ?? ''}';
      return Destination.values.where((destination) => destination.path == path).firstOrNull;
    }

    void follow() => state = current() ?? state;
    delegate.addListener(follow);
    ref.onDispose(() => delegate.removeListener(follow));
    return current() ?? Destination.home;
  }
}
