import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/attachments/presentation/file_screen.dart';
import '../features/auth/domain/auth_state.dart';
import '../features/auth/presentation/auth_controller.dart';
import '../features/auth/presentation/confirm_identity.dart';
import '../features/auth/presentation/recovery_screen.dart';
import '../features/auth/presentation/sign_in_screen.dart';
import '../features/capture/presentation/add_sheet.dart';
import '../features/capture/presentation/expense_form_screen.dart';
import '../features/capture/presentation/reading_form_screen.dart';
import '../features/care/presentation/care_screen.dart';
import '../features/care/presentation/reminder_form_screen.dart';
import '../features/care/presentation/reminder_sheet.dart';
import '../features/dashboard/presentation/home_screen.dart';
import '../features/export/presentation/export_sheet.dart';
import '../features/history/presentation/history_screen.dart';
import '../features/history/presentation/edit_record.dart';
import '../features/history/presentation/record_sheet.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/settings/presentation/about_screen.dart';
import '../features/settings/presentation/garage_settings_screen.dart';
import '../features/settings/presentation/sessions_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/statistics/presentation/stats_screen.dart';
import '../features/sync/presentation/needs_attention_screen.dart';
import '../features/sync/presentation/sync_sheet.dart';
import '../features/vehicles/presentation/delete_vehicle_sheet.dart';
import '../features/vehicles/presentation/vehicle_form_screen.dart';
import '../features/vehicles/presentation/vehicle_profile_screen.dart';
import '../features/vehicles/presentation/vehicle_sheet.dart';
import '../features/vehicles/presentation/vehicles_screen.dart';
import 'platform/page.dart';
import 'sheet.dart';
import 'shell.dart';

abstract final class Routes {
  static const home = '/', history = '/history', care = '/care', stats = '/stats';
  static const settings = '/settings', about = '/settings/about';
  static const garageSettings = '/settings/garage';
  static const sessions = '/settings/sessions', notifications = '/settings/notifications';
  static const attention = '/attention';
  static const signIn = '/sign-in';

  /// Django serves these pages, so only the browser itself can open them.
  static const administration = '/admin/';

  /// Only an operator's link leads here. Django serves the app at this address too.
  static const recovery = '/auth/recovery';
  static const vehicles = '/vehicles', newVehicle = '/vehicles/new';
  static String vehicle(String id) => '$vehicles/$id';
  static String vehicleHistory(String id) => '$vehicles/$id/history';
  static String editVehicle(String id) => '${vehicle(id)}/edit';

  /// One record over History.
  static String record(String clientId) => '${_over(history, Sheet.record.segment)}?record=$clientId';

  /// One reminder over Care, and the form to change it. With [due], only what makes it due.
  static String reminder(String id) => '${_over(care, Sheet.reminder.segment)}?reminder=$id';
  static String editReminder(String id, {bool due = false}) => '$care/edit?reminder=$id${due ? '&only=due' : ''}';

  /// The form for a new reminder, over the page at [location]. [note] or [visit] is the record it
  /// starts from, and [logged] says that the visit was saved a moment ago.
  static String newReminder(String location, {String? note, String? visit, bool logged = false}) {
    final from = [if (note != null) 'note=$note', if (visit != null) 'visit=$visit', if (logged) 'logged=1'];
    return '${_over(location, 'new-reminder')}${from.isEmpty ? '' : '?${from.join('&')}'}';
  }

  /// Forms for a new record, over the page at [location].
  static String fuel(String location) => _over(location, 'fuel');
  static String charging(String location) => _over(location, 'charging');
  static String note(String location) => _over(location, 'note');
  static String expense(String location) => _over(location, 'expense');
  static String reading(String location) => _over(location, 'odometer');
  static String maintenance(String location) => _over(location, 'maintenance');
}

/// Sheets open at the address of the page under them plus one of these.
enum Sheet {
  add('add'),
  vehicles('choose-vehicle'),
  sync('sync'),
  confirm('confirm', everywhere: false),
  record('record', everywhere: false),
  reminder('reminder', everywhere: false),
  export('export', everywhere: false),
  deleteVehicle('delete', everywhere: false);

  const Sheet(this.segment, {this.everywhere = true});
  final String segment;

  /// Whether every page can open it, or only the ones that say so.
  final bool everywhere;
}

String _over(String location, String segment) => '${location == Routes.home ? '' : location}/$segment';

const _openedInApp = 'opened-in-app';

/// Open [sheet] over the page at [location].
void openSheet(BuildContext context, Sheet sheet, String location) =>
    context.go(_over(location, sheet.segment), extra: _openedInApp);

/// Open the sheet of one record over History.
void openRecord(BuildContext context, String clientId) => context.go(Routes.record(clientId), extra: _openedInApp);

/// Open the sheet of one reminder over Care.
void openReminder(BuildContext context, String id) => context.go(Routes.reminder(id), extra: _openedInApp);

/// Show an attached file over the page at [location], which may have a query of its own.
void openFile(BuildContext context, String clientId, String location) {
  final under = Uri.parse(location);
  final address = Uri(path: _over(under.path, 'file'), queryParameters: {...under.queryParameters, 'file': clientId});
  openForm(context, '$address', location);
}

/// The page under an attached file.
String beneathFile(GoRouterState state) {
  final rest = {...state.uri.queryParameters}..remove('file');
  return '${Uri(path: beneathSheet(state), queryParameters: rest.isEmpty ? null : rest)}';
}

/// Whether the history entry before this sheet is the page under it.
bool openedInApp(GoRouterState state) => state.extra == _openedInApp;

/// Open the full-screen form at [path] from the page at [location].
void openForm(BuildContext context, String path, String location) => context.go(path, extra: '$_openedFrom$location');

const _openedFrom = 'opened-from ';

/// The page behind this form in the browser's history, or null when it was opened by its address.
String? openedFrom(GoRouterState state) => switch (state.extra) {
  final String extra when extra.startsWith(_openedFrom) => extra.substring(_openedFrom.length),
  _ => null,
};

/// Step back to the page the form came from. Without one, replace the form with [otherwise].
void closeForm(BuildContext context, GoRouterState state, String otherwise) {
  if (openedFrom(state) != null && stepBack()) return;
  Router.neglect(context, () => context.go(otherwise));
}

/// The page under a sheet, or under a form that opens over any page.
String beneathSheet(GoRouterState state) {
  final path = state.uri.path;
  final cut = path.lastIndexOf('/');
  return cut == 0 ? Routes.home : path.substring(0, cut);
}

/// The page a visitor asked for before sign-in replaced it. The identity provider's round trip
/// loads the app again, so the server has to carry this back.
class RequestedPage {
  String address = Routes.home;
}

final requestedPageProvider = Provider((ref) => RequestedPage());

/// The administration page that sent a visitor to sign in, as administration.py names it.
String? _administrationPage(GoRouterState state) => switch (state.uri.queryParameters['next']) {
  final page? when page.startsWith(Routes.administration) => page,
  _ => null,
};

final routerProvider = Provider<GoRouter>((ref) {
  final navigator = GlobalKey<NavigatorState>();

  GoRoute sheetRoute(Sheet sheet, {List<RouteBase> routes = const []}) => GoRoute(
    path: sheet.segment,
    routes: routes,
    parentNavigatorKey: navigator,
    pageBuilder: (context, state) => SheetPage(
      // A related record opens the same sheet path with a different query. The modal
      // builds its child once, so each record needs its own page identity.
      key: sheet == Sheet.record || sheet == Sheet.reminder ? ValueKey(state.uri.toString()) : state.pageKey,
      child: switch (sheet) {
        Sheet.add => AddSheet(state: state),
        Sheet.vehicles => VehicleSheet(state: state),
        Sheet.sync => SyncSheet(state: state),
        Sheet.confirm => ConfirmSheet(state: state),
        Sheet.record => RecordSheet(state: state),
        Sheet.reminder => ReminderSheet(state: state),
        Sheet.export => ExportSheet(state: state),
        Sheet.deleteVehicle => DeleteVehicleSheet(state: state, vehicleId: state.pathParameters['id']!),
      },
    ),
  );

  // Forms cover the bar and the header.
  GoRoute form(String path, Widget Function(GoRouterState) screen, {List<RouteBase> routes = const []}) => GoRoute(
    path: path,
    routes: routes,
    parentNavigatorKey: navigator,
    pageBuilder: (context, state) => NoTransitionPage(key: state.pageKey, child: screen(state)),
  );

  // Over whatever lists files. The page below stays alive with everything typed into it.
  GoRoute file() => form('file', (state) => FileScreen(state: state));

  // Whatever opens over any page.
  List<RouteBase> covers() => [
    for (final sheet in Sheet.values)
      if (sheet.everywhere) sheetRoute(sheet),
    form('fuel', (state) => ReadingFormScreen(state: state, fuel: true), routes: [file()]),
    form('charging', (state) => ReadingFormScreen(state: state, charging: true), routes: [file()]),
    form('note', (state) => ReadingFormScreen(state: state, note: true), routes: [file()]),
    form('expense', (state) => ExpenseFormScreen(state: state), routes: [file()]),
    form('odometer', (state) => ReadingFormScreen(state: state), routes: [file()]),
    form('maintenance', (state) => ReadingFormScreen(state: state, maintenance: true), routes: [file()]),
    form('new-reminder', (state) => ReminderFormScreen(state: state)),
  ];

  StatefulShellBranch branch(String path, Widget screen, {List<RouteBase> routes = const []}) => StatefulShellBranch(
    routes: [
      GoRoute(
        path: path,
        pageBuilder: (context, state) => NoTransitionPage(child: screen),
        // Covers first, because a vehicle's address would match any other segment.
        routes: [...covers(), ...routes],
      ),
    ],
  );

  final router = GoRouter(
    navigatorKey: navigator,
    redirect: (context, state) {
      final signingIn = state.matchedLocation == Routes.signIn;
      switch (ref.read(authControllerProvider)) {
        case SignedOut(:final chosen) when !signingIn && state.matchedLocation != Routes.recovery:
          ref.read(requestedPageProvider).address = chosen ? Routes.home : state.uri.toString();
          return Routes.signIn;
        case SignedIn() when signingIn:
          final page = _administrationPage(state);
          if (page == null) return Routes.home;
          replacePage(page);
          return null;
        default:
          return null;
      }
    },
    onException: (context, state, router) => router.go(Routes.home),
    routes: [
      // Each branch stays alive, so a page keeps its scroll position and inputs while another is open.
      StatefulShellRoute.indexedStack(
        pageBuilder: (context, state, navigation) => NoTransitionPage(
          child: AppShell(location: state.uri.path, navigation: navigation),
        ),
        branches: [
          branch(Routes.home, const HomeScreen()),
          branch(
            Routes.history,
            const HistoryScreen(),
            routes: [
              sheetRoute(Sheet.record, routes: [file()]),
              sheetRoute(Sheet.export),
              form('edit', (state) => EditRecord(key: ValueKey(state.uri), state: state)),
            ],
          ),
          branch(
            Routes.care,
            const CareScreen(),
            routes: [
              sheetRoute(Sheet.reminder),
              form('edit', (state) => ReminderFormScreen(key: ValueKey(state.uri), state: state)),
            ],
          ),
          branch(Routes.stats, const StatsScreen(), routes: [sheetRoute(Sheet.export)]),
          branch(
            Routes.settings,
            const SettingsScreen(),
            routes: [
              form('garage', (state) => GarageSettingsScreen(state: state)),
              GoRoute(
                path: 'about',
                pageBuilder: (context, state) => const NoTransitionPage(child: AboutScreen()),
                routes: covers(),
              ),
              GoRoute(
                path: 'notifications',
                pageBuilder: (context, state) => const NoTransitionPage(child: NotificationsScreen()),
                routes: covers(),
              ),
              GoRoute(
                path: 'sessions',
                pageBuilder: (context, state) =>
                    NoTransitionPage(child: SessionsScreen(outcome: state.uri.queryParameters['identity'])),
                routes: [...covers(), sheetRoute(Sheet.confirm)],
              ),
            ],
          ),
          branch(
            Routes.vehicles,
            const VehiclesScreen(),
            routes: [
              form('new', (state) => VehicleFormScreen(state: state)),
              GoRoute(
                path: ':id',
                pageBuilder: (context, state) =>
                    NoTransitionPage(child: VehicleProfileScreen(vehicleId: state.pathParameters['id']!)),
                routes: [
                  ...covers(),
                  file(),
                  sheetRoute(Sheet.deleteVehicle),
                  GoRoute(
                    path: 'history',
                    pageBuilder: (context, state) =>
                        NoTransitionPage(child: VehicleHistoryScreen(vehicleId: state.pathParameters['id']!)),
                    routes: [...covers(), sheetRoute(Sheet.export)],
                  ),
                  form('edit', (state) => VehicleFormScreen(state: state, vehicleId: state.pathParameters['id'])),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: Routes.attention,
        parentNavigatorKey: navigator,
        pageBuilder: (context, state) => NoTransitionPage(
          key: state.pageKey,
          child: NeedsAttentionScreen(state: state),
        ),
        routes: [
          file(),
          form('edit', (state) => EditRecord(key: ValueKey(state.uri), state: state)),
        ],
      ),
      GoRoute(
        path: Routes.signIn,
        // The server adds a notice after a provider sign-in that did not work out.
        pageBuilder: (context, state) => NoTransitionPage(
          child: SignInScreen(
            notice: state.uri.queryParameters['notice'],
            administrationPage: _administrationPage(state),
          ),
        ),
      ),
      GoRoute(
        path: Routes.recovery,
        pageBuilder: (context, state) =>
            NoTransitionPage(child: RecoveryScreen(token: state.uri.queryParameters['token'] ?? '')),
      ),
    ],
  );
  ref
    ..onDispose(router.dispose)
    ..listen(authControllerProvider, (previous, next) {
      final context = navigator.currentContext;
      if (context == null || previous.runtimeType == next.runtimeType) return;
      // Replace the history entry. Otherwise Back returns to a page that redirects forward again.
      Router.neglect(context, router.refresh);
    });
  return router;
});

final routerConfigProvider = Provider<RouterConfig<RouteMatchList>>((ref) {
  final router = ref.watch(routerProvider);
  return RouterConfig(
    routerDelegate: router.routerDelegate,
    routeInformationParser: router.routeInformationParser,
    routeInformationProvider: _QuietRedirects(router.routeInformationProvider),
    backButtonDispatcher: router.backButtonDispatcher,
  );
});

/// Back and Forward can reach a page that redirects, such as History after signing out. By default
/// the redirect adds a history entry, so the next Back lands on the same page and bounces again.
/// This replaces the entry instead.
class _QuietRedirects extends RouteInformationProvider {
  _QuietRedirects(this._inner);
  final GoRouteInformationProvider _inner;

  @override
  RouteInformation get value => _inner.value;

  @override
  void addListener(VoidCallback listener) => _inner.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _inner.removeListener(listener);

  @override
  void routerReportsNewRouteInformation(
    RouteInformation routeInformation, {
    RouteInformationReportingType type = RouteInformationReportingType.none,
  }) {
    // The app's own requests carry a RouteInformationState. Anything else came from the browser.
    final fromBrowser = value.state is! RouteInformationState;
    final redirected = value.uri.path != routeInformation.uri.path;
    _inner.routerReportsNewRouteInformation(
      routeInformation,
      type: fromBrowser && redirected ? RouteInformationReportingType.neglect : type,
    );
  }
}
