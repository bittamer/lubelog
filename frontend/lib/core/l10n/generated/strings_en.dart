// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'strings.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class StringsEn extends Strings {
  StringsEn([String locale = 'en']) : super(locale);

  @override
  String get home => 'Home';

  @override
  String get history => 'History';

  @override
  String get care => 'Care';

  @override
  String get stats => 'Stats';

  @override
  String get add => 'Add';

  @override
  String get settings => 'Settings';

  @override
  String get close => 'Close';

  @override
  String get allVehicles => 'All vehicles';

  @override
  String get noVehicles => 'No vehicles yet';

  @override
  String get homeEmpty =>
      'Adding vehicles isn’t available in this version. Once you have one, its odometer, spending and upcoming work appear here.';

  @override
  String get historyEmptyTitle => 'Nothing logged yet';

  @override
  String get historyEmpty => 'Your records appear here by month, whether you log every fill-up or two services a year.';

  @override
  String get careEmptyTitle => 'Nothing scheduled';

  @override
  String get careEmpty => 'Services, taxes and other due dates appear here once you add reminders.';

  @override
  String get statsEmptyTitle => 'Nothing to chart yet';

  @override
  String get statsEmpty =>
      'Trends grow from the records you choose to keep. A missing reading stays blank and never counts as zero.';

  @override
  String get addTitle => 'Add a record';

  @override
  String get fuel => 'Fuel';

  @override
  String get fuelHint => 'A full or partial fill-up';

  @override
  String get charging => 'Charging';

  @override
  String get chargingHint => 'A home or public session';

  @override
  String get maintenance => 'Maintenance';

  @override
  String get maintenanceHint => 'Service, repair or upgrade';

  @override
  String get expense => 'Expense';

  @override
  String get expenseHint => 'Insurance, tax, parking or toll';

  @override
  String get odometer => 'Odometer';

  @override
  String get odometerHint => 'A reading on its own';

  @override
  String get note => 'Note';

  @override
  String get noteHint => 'Anything worth remembering';

  @override
  String captureLater(String kind) {
    return '$kind can’t be logged yet. That arrives in a later version.';
  }

  @override
  String get chooseVehicle => 'Choose a vehicle';

  @override
  String get signedInAs => 'Signed in as';

  @override
  String get username => 'Username';

  @override
  String get role => 'Role';

  @override
  String get roleAdministrator => 'Installation administrator';

  @override
  String get roleOwner => 'Owner';

  @override
  String get displayAndUnits => 'Display and units';

  @override
  String get appearance => 'Appearance';

  @override
  String get appearanceSystem => 'System';

  @override
  String get appearanceLight => 'Light';

  @override
  String get appearanceDark => 'Dark';

  @override
  String get language => 'Language';

  @override
  String get distance => 'Distance';

  @override
  String get volume => 'Volume';

  @override
  String get gallonUs => 'gal (US)';

  @override
  String get fuelEfficiency => 'Fuel efficiency';

  @override
  String get chargingEfficiency => 'Charging efficiency';

  @override
  String get spending => 'Spending';

  @override
  String get exampleNote => 'Example figures. These choices stay in this browser.';

  @override
  String get about => 'About Odometrix';

  @override
  String get aboutHint => 'Version, origins and license';

  @override
  String version(String number) {
    return 'Version $number';
  }

  @override
  String get origins => 'Origins';

  @override
  String get originsText =>
      'Odometrix is an independent rewrite of LubeLogger, originally developed by Hargata Softworks.';

  @override
  String get lubeLoggerLink => 'LubeLogger on GitHub';

  @override
  String get license => 'License';

  @override
  String get licenseText => 'Odometrix and LubeLogger are available under the MIT License.';

  @override
  String get typeface => 'Typeface';

  @override
  String get typefaceText => 'Barlow, by The Barlow Project Authors, under the SIL Open Font License 1.1.';

  @override
  String get signOut => 'Sign out';

  @override
  String get signingOut => 'Signing out…';

  @override
  String get signOutFailed => 'Can’t reach Odometrix, so you’re still signed in. Try again when you’re connected.';

  @override
  String get cantConnect => 'Can’t reach Odometrix. Check your connection.';

  @override
  String get tryAgain => 'Try again';

  @override
  String get connecting => 'Connecting…';

  @override
  String get signIn => 'Sign in';

  @override
  String get signingIn => 'Signing in…';

  @override
  String get password => 'Password';

  @override
  String get show => 'Show';

  @override
  String get hide => 'Hide';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get signInIncomplete => 'Enter your username and password.';

  @override
  String get signInWrong => 'That username and password don’t match. Check both and try again.';

  @override
  String get signInUnreachable => 'Can’t reach Odometrix. Check your connection and try again.';

  @override
  String get signInFailed => 'Odometrix couldn’t sign you in. Try again.';

  @override
  String get sessionEnded => 'Your session ended. Sign in again to continue.';

  @override
  String get passwordOff => 'Password sign-in is off on this installation.';

  @override
  String signInWith(String provider) {
    return 'Sign in with $provider';
  }

  @override
  String openingProvider(String provider) {
    return 'Opening $provider…';
  }

  @override
  String get orPassword => 'or use a password';

  @override
  String providerHelp(String provider) {
    return '$provider confirms who you are, then brings you back here.';
  }

  @override
  String providerCancelled(String provider) {
    return 'You cancelled signing in with $provider. Nothing changed.';
  }

  @override
  String providerRefused(String provider) {
    return 'Your $provider account isn’t allowed in here. If it asked to share your groups, try again and allow that. Otherwise ask the person who runs Odometrix.';
  }

  @override
  String get accountDisabled => 'This account is turned off. Ask the person who runs Odometrix.';

  @override
  String providerDown(String provider) {
    return 'Can’t reach $provider right now. Try again in a few minutes.';
  }

  @override
  String get signInExpired => 'That sign-in expired or was already used. Try again.';

  @override
  String providerUnverified(String provider) {
    return 'Odometrix couldn’t verify the answer from $provider. Try again.';
  }

  @override
  String get signedOut => 'You’re signed out.';

  @override
  String providerStillSignedIn(String provider) {
    return 'You’re signed out here. $provider didn’t respond, so you’re still signed in there.';
  }

  @override
  String signOutProvider(String provider) {
    return 'Sign out of $provider too';
  }

  @override
  String signOutProviderHelp(String provider) {
    return 'On a shared device, sign out of $provider too. Otherwise the next person can open your account without signing in.';
  }
}
