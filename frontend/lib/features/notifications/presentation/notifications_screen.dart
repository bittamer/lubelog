import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/router.dart';
import '../../../core/api/api_failure.dart';
import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/notification_preferences.dart';

/// What to hear about, and where. Every choice is saved at once.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  bool _busy = false, _askTopic = false;
  (String Function(Strings), NoticeTone)? _notice;

  @override
  void initState() {
    super.initState();
    // The copy here has no topic, and another device may have changed something.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_controller case final controller?) unawaited(controller.refresh().then((_) {}, onError: (_) {}));
    });
  }

  NotificationPreferencesController? get _controller {
    final account = mounted ? ref.read(accountIdProvider) : null;
    return account == null ? null : ref.read(notificationPreferencesProvider(account).notifier);
  }

  Future<void> _run(
    Future<void> Function(NotificationPreferencesController) action, {
    String Function(Strings)? done,
  }) async {
    final controller = _controller;
    if (_busy || controller == null) return;
    setState(() {
      _busy = true;
      _askTopic = false;
      _notice = null;
    });
    try {
      await action(controller);
      if (done != null) _notice = (done, NoticeTone.information);
    } on ApiFailure catch (failure) {
      _notice = switch (failure.code) {
        'ntfy_unavailable' => ((s) => s.notifyNoNtfy, NoticeTone.problem),
        _ => ((s) => s.changeFailed, NoticeTone.problem),
      };
    }
    if (mounted) setState(() => _busy = false);
  }

  void _change(Map<String, Object?> changes) => unawaited(_run((controller) => controller.change(changes)));

  Future<void> _copy(String topic) async {
    (String Function(Strings), NoticeTone) said = ((s) => s.notifyCopied, NoticeTone.information);
    try {
      await Clipboard.setData(ClipboardData(text: topic));
    } on Object {
      said = ((s) => s.notifyNotCopied, NoticeTone.problem);
    }
    if (mounted) setState(() => _notice = said);
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountIdProvider);
    if (account == null) return const SizedBox.shrink();
    final s = Strings.of(context);
    final state = ref.watch(notificationPreferencesProvider(account)), chosen = state.value;
    final notice = switch (_notice) {
      (final text, final tone) => (text(s), tone),
      null when chosen?.ntfyFailing ?? false => (s.notifyFailing, NoticeTone.warning),
      null => null,
    };
    return PageBody(
      children: [
        BackLink(s.settings, onPressed: () => context.go(Routes.settings)),
        PageTitle(s.notifications),
        if (notice case (final text, final tone)) ...[const SizedBox(height: 14), Notice(text, tone: tone)],
        if (chosen != null) ...[
          ..._app(s, chosen),
          ..._ntfy(s, chosen),
          ..._vehicles(s, chosen),
          ..._odometer(s, chosen),
        ] else if (state.isLoading) ...[
          const SizedBox(height: Space.xl),
          Text(s.opening, style: sans(15, color: Signal.of(context).muted)),
        ] else ...[
          const SizedBox(height: Space.lg),
          Notice(s.notifyNotHere, tone: NoticeTone.problem),
          const SizedBox(height: Space.md),
          ActionButton(
            label: s.tryAgain,
            style: ActionStyle.outlined,
            onPressed: () => ref.invalidate(notificationPreferencesProvider(account)),
          ),
        ],
      ],
    );
  }

  List<Widget> _app(Strings s, NotificationPreferences chosen) => [
    SectionTitle(s.notifyInApp),
    const SizedBox(height: Space.sm),
    TickRow(
      label: s.notifyCount,
      hint: s.notifyCountHint,
      value: chosen.countInApp,
      onChanged: (on) => _change({'count_in_app': on}),
    ),
  ];

  List<Widget> _ntfy(Strings s, NotificationPreferences chosen) {
    final server = chosen.ntfyServer.replaceFirst(RegExp('^https?://'), '');
    const gap = SizedBox(height: Space.sm), wide = SizedBox(height: Space.md);
    return [
      SectionTitle(s.notifyNtfy),
      gap,
      // Whoever turned messages on can always turn them off.
      if (chosen.ntfyAvailable || chosen.ntfyEnabled)
        TickRow(
          label: s.notifySend,
          hint: chosen.ntfyAvailable ? s.notifySendHint(server) : s.notifyNoNtfy,
          value: chosen.ntfyEnabled,
          onChanged: (on) => _change({'ntfy_enabled': on}),
        )
      else
        _hint(s.notifyNoNtfy),
      if (chosen.ntfyAvailable && chosen.ntfyEnabled && chosen.ntfyTopic.isNotEmpty) ...[
        gap,
        SelectionArea(child: FactPanel(facts: {s.notifyServer: server, s.notifyTopic: chosen.ntfyTopic})),
        gap,
        _hint(s.notifySubscribe),
        wide,
        ActionButton(label: s.notifyCopy, style: ActionStyle.outlined, onPressed: () => _copy(chosen.ntfyTopic)),
        wide,
        if (_askTopic) ...[
          Notice(s.notifyNewTopicAsk, tone: NoticeTone.warning),
          wide,
          ActionButton(
            label: s.notifyNewTopic,
            onPressed: () => _run((controller) => controller.newTopic(), done: (s) => s.notifyNewTopicDone),
          ),
          wide,
          ActionButton(
            label: s.cancel,
            style: ActionStyle.outlined,
            onPressed: () => setState(() => _askTopic = false),
          ),
        ] else
          ActionButton(
            label: s.notifyNewTopic,
            style: ActionStyle.outlined,
            onPressed: () => setState(() => _askTopic = true),
          ),
        gap,
        _hint(
          s.notifyLanguage(switch (chosen.language) {
            MessageLanguage.en => 'English',
            MessageLanguage.id => 'Bahasa Indonesia',
          }, chosen.timeZone),
        ),
      ],
    ];
  }

  List<Widget> _vehicles(Strings s, NotificationPreferences chosen) {
    final vehicles = ref.watch(followedVehiclesProvider);
    // With one vehicle there is nothing to choose.
    if (vehicles.length < 2 && chosen.allVehicles) return const [];
    return [
      SectionTitle(s.vehicles),
      const SizedBox(height: Space.sm),
      SegmentedChoice(
        label: s.notifyWhich,
        options: {true: s.notifyAll, false: s.notifyChosen},
        selected: chosen.allVehicles,
        // Start from all of them, so that nothing goes quiet before its owner says so.
        onSelected: (all) => _change({
          'all_vehicles': all,
          if (!all && !vehicles.containsValue(true)) 'vehicle_ids': [for (final vehicle in vehicles.keys) vehicle.id],
        }),
      ),
      if (!chosen.allVehicles) ...[
        const SizedBox(height: Space.xs),
        for (final MapEntry(key: vehicle, value: on) in vehicles.entries)
          TickRow(
            label: vehicle.name,
            value: on,
            onChanged: (on) => _change({
              'vehicle_ids': [...chosen.vehicleIds.where((id) => id != vehicle.id), if (on) vehicle.id],
            }),
          ),
      ],
    ];
  }

  List<Widget> _odometer(Strings s, NotificationPreferences chosen) => [
    SectionTitle(s.notifyOdometer),
    const SizedBox(height: Space.sm),
    SegmentedChoice<int?>(
      label: s.notifyOdometerEvery,
      options: {
        null: s.notifyOff,
        for (final days in const [7, 14, 30, 90]) days: '$days',
      },
      selected: chosen.odometerDays,
      onSelected: (days) => _change({'odometer_days': days}),
    ),
    const SizedBox(height: Space.sm),
    _hint(s.notifyOdometerHint),
  ];

  Widget _hint(String text) => Text(text, style: sans(13, color: Signal.of(context).muted));
}
