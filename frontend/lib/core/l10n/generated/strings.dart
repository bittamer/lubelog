import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'strings_en.dart';
import 'strings_id.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of Strings
/// returned by `Strings.of(context)`.
///
/// Applications need to include `Strings.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/strings.dart';
///
/// return MaterialApp(
///   localizationsDelegates: Strings.localizationsDelegates,
///   supportedLocales: Strings.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the Strings.supportedLocales
/// property.
abstract class Strings {
  Strings(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static Strings of(BuildContext context) {
    return Localizations.of<Strings>(context, Strings)!;
  }

  static const LocalizationsDelegate<Strings> delegate = _StringsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('id')];

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// No description provided for @history.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get history;

  /// No description provided for @care.
  ///
  /// In en, this message translates to:
  /// **'Care'**
  String get care;

  /// No description provided for @stats.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get stats;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @allVehicles.
  ///
  /// In en, this message translates to:
  /// **'All vehicles'**
  String get allVehicles;

  /// No description provided for @noVehicles.
  ///
  /// In en, this message translates to:
  /// **'No vehicles yet'**
  String get noVehicles;

  /// No description provided for @homeEmpty.
  ///
  /// In en, this message translates to:
  /// **'Adding vehicles isn’t available in this version. Once you have one, its odometer, spending and upcoming work appear here.'**
  String get homeEmpty;

  /// No description provided for @historyEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing logged yet'**
  String get historyEmptyTitle;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your records appear here by month, whether you log every fill-up or two services a year.'**
  String get historyEmpty;

  /// No description provided for @careEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing scheduled'**
  String get careEmptyTitle;

  /// No description provided for @careEmpty.
  ///
  /// In en, this message translates to:
  /// **'Services, taxes and other due dates appear here once you add reminders.'**
  String get careEmpty;

  /// No description provided for @statsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing to chart yet'**
  String get statsEmptyTitle;

  /// No description provided for @statsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Trends grow from the records you choose to keep. A missing reading stays blank and never counts as zero.'**
  String get statsEmpty;

  /// No description provided for @addTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a record'**
  String get addTitle;

  /// No description provided for @fuel.
  ///
  /// In en, this message translates to:
  /// **'Fuel'**
  String get fuel;

  /// No description provided for @fuelHint.
  ///
  /// In en, this message translates to:
  /// **'A full or partial fill-up'**
  String get fuelHint;

  /// No description provided for @charging.
  ///
  /// In en, this message translates to:
  /// **'Charging'**
  String get charging;

  /// No description provided for @chargingHint.
  ///
  /// In en, this message translates to:
  /// **'A home or public session'**
  String get chargingHint;

  /// No description provided for @maintenance.
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get maintenance;

  /// No description provided for @maintenanceHint.
  ///
  /// In en, this message translates to:
  /// **'Service, repair or upgrade'**
  String get maintenanceHint;

  /// No description provided for @expense.
  ///
  /// In en, this message translates to:
  /// **'Expense'**
  String get expense;

  /// No description provided for @expenseHint.
  ///
  /// In en, this message translates to:
  /// **'Insurance, tax, parking or toll'**
  String get expenseHint;

  /// No description provided for @odometer.
  ///
  /// In en, this message translates to:
  /// **'Odometer'**
  String get odometer;

  /// No description provided for @odometerHint.
  ///
  /// In en, this message translates to:
  /// **'A reading on its own'**
  String get odometerHint;

  /// No description provided for @note.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get note;

  /// No description provided for @noteHint.
  ///
  /// In en, this message translates to:
  /// **'Anything worth remembering'**
  String get noteHint;

  /// No description provided for @captureLater.
  ///
  /// In en, this message translates to:
  /// **'{kind} can’t be logged yet. That arrives in a later version.'**
  String captureLater(String kind);

  /// No description provided for @chooseVehicle.
  ///
  /// In en, this message translates to:
  /// **'Choose a vehicle'**
  String get chooseVehicle;

  /// No description provided for @signedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as'**
  String get signedInAs;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @role.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get role;

  /// No description provided for @roleAdministrator.
  ///
  /// In en, this message translates to:
  /// **'Installation administrator'**
  String get roleAdministrator;

  /// No description provided for @roleOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get roleOwner;

  /// No description provided for @displayAndUnits.
  ///
  /// In en, this message translates to:
  /// **'Display and units'**
  String get displayAndUnits;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @appearanceSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get appearanceSystem;

  /// No description provided for @appearanceLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceLight;

  /// No description provided for @appearanceDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get appearanceDark;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @distance.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get distance;

  /// No description provided for @volume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get volume;

  /// No description provided for @gallonUs.
  ///
  /// In en, this message translates to:
  /// **'gal (US)'**
  String get gallonUs;

  /// No description provided for @fuelEfficiency.
  ///
  /// In en, this message translates to:
  /// **'Fuel efficiency'**
  String get fuelEfficiency;

  /// No description provided for @chargingEfficiency.
  ///
  /// In en, this message translates to:
  /// **'Charging efficiency'**
  String get chargingEfficiency;

  /// No description provided for @spending.
  ///
  /// In en, this message translates to:
  /// **'Spending'**
  String get spending;

  /// No description provided for @exampleNote.
  ///
  /// In en, this message translates to:
  /// **'Example figures. These choices stay in this browser.'**
  String get exampleNote;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About Odometrix'**
  String get about;

  /// No description provided for @aboutHint.
  ///
  /// In en, this message translates to:
  /// **'Version, origins and license'**
  String get aboutHint;

  /// No description provided for @version.
  ///
  /// In en, this message translates to:
  /// **'Version {number}'**
  String version(String number);

  /// No description provided for @origins.
  ///
  /// In en, this message translates to:
  /// **'Origins'**
  String get origins;

  /// No description provided for @originsText.
  ///
  /// In en, this message translates to:
  /// **'Odometrix is an independent rewrite of LubeLogger, originally developed by Hargata Softworks.'**
  String get originsText;

  /// No description provided for @lubeLoggerLink.
  ///
  /// In en, this message translates to:
  /// **'LubeLogger on GitHub'**
  String get lubeLoggerLink;

  /// No description provided for @license.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get license;

  /// No description provided for @licenseText.
  ///
  /// In en, this message translates to:
  /// **'Odometrix and LubeLogger are available under the MIT License.'**
  String get licenseText;

  /// No description provided for @typeface.
  ///
  /// In en, this message translates to:
  /// **'Typeface'**
  String get typeface;

  /// No description provided for @typefaceText.
  ///
  /// In en, this message translates to:
  /// **'Barlow, by The Barlow Project Authors, under the SIL Open Font License 1.1.'**
  String get typefaceText;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @signingOut.
  ///
  /// In en, this message translates to:
  /// **'Signing out…'**
  String get signingOut;

  /// No description provided for @signOutFailed.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix, so you’re still signed in. Try again when you’re connected.'**
  String get signOutFailed;

  /// No description provided for @cantConnect.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix. Check your connection.'**
  String get cantConnect;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @connecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get connecting;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @signingIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get signingIn;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @show.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get show;

  /// No description provided for @hide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get hide;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @signInIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Enter your username and password.'**
  String get signInIncomplete;

  /// No description provided for @signInWrong.
  ///
  /// In en, this message translates to:
  /// **'That username and password don’t match. Check both and try again.'**
  String get signInWrong;

  /// No description provided for @signInUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix. Check your connection and try again.'**
  String get signInUnreachable;

  /// No description provided for @signInFailed.
  ///
  /// In en, this message translates to:
  /// **'Odometrix couldn’t sign you in. Try again.'**
  String get signInFailed;

  /// No description provided for @sessionEnded.
  ///
  /// In en, this message translates to:
  /// **'Your session ended. Sign in again to continue.'**
  String get sessionEnded;

  /// No description provided for @passwordOff.
  ///
  /// In en, this message translates to:
  /// **'Password sign-in is off on this installation.'**
  String get passwordOff;

  /// No description provided for @signInWith.
  ///
  /// In en, this message translates to:
  /// **'Sign in with {provider}'**
  String signInWith(String provider);

  /// No description provided for @openingProvider.
  ///
  /// In en, this message translates to:
  /// **'Opening {provider}…'**
  String openingProvider(String provider);

  /// No description provided for @orPassword.
  ///
  /// In en, this message translates to:
  /// **'or use a password'**
  String get orPassword;

  /// No description provided for @providerHelp.
  ///
  /// In en, this message translates to:
  /// **'{provider} confirms who you are, then brings you back here.'**
  String providerHelp(String provider);

  /// No description provided for @providerCancelled.
  ///
  /// In en, this message translates to:
  /// **'You cancelled signing in with {provider}. Nothing changed.'**
  String providerCancelled(String provider);

  /// No description provided for @providerRefused.
  ///
  /// In en, this message translates to:
  /// **'Your {provider} account isn’t allowed in here. If it asked to share your groups, try again and allow that. Otherwise ask the person who runs Odometrix.'**
  String providerRefused(String provider);

  /// No description provided for @accountDisabled.
  ///
  /// In en, this message translates to:
  /// **'This account is turned off. Ask the person who runs Odometrix.'**
  String get accountDisabled;

  /// No description provided for @providerDown.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach {provider} right now. Try again in a few minutes.'**
  String providerDown(String provider);

  /// No description provided for @signInExpired.
  ///
  /// In en, this message translates to:
  /// **'That sign-in expired or was already used. Try again.'**
  String get signInExpired;

  /// No description provided for @providerUnverified.
  ///
  /// In en, this message translates to:
  /// **'Odometrix couldn’t verify the answer from {provider}. Try again.'**
  String providerUnverified(String provider);

  /// No description provided for @signedOut.
  ///
  /// In en, this message translates to:
  /// **'You’re signed out.'**
  String get signedOut;

  /// No description provided for @providerStillSignedIn.
  ///
  /// In en, this message translates to:
  /// **'You’re signed out here. {provider} didn’t respond, so you’re still signed in there.'**
  String providerStillSignedIn(String provider);

  /// No description provided for @signOutProvider.
  ///
  /// In en, this message translates to:
  /// **'Sign out of {provider} too'**
  String signOutProvider(String provider);

  /// No description provided for @signOutProviderHelp.
  ///
  /// In en, this message translates to:
  /// **'On a shared device, sign out of {provider} too. Otherwise the next person can open your account without signing in.'**
  String signOutProviderHelp(String provider);
}

class _StringsDelegate extends LocalizationsDelegate<Strings> {
  const _StringsDelegate();

  @override
  Future<Strings> load(Locale locale) {
    return SynchronousFuture<Strings>(lookupStrings(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'id'].contains(locale.languageCode);

  @override
  bool shouldReload(_StringsDelegate old) => false;
}

Strings lookupStrings(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return StringsEn();
    case 'id':
      return StringsId();
  }

  throw FlutterError(
    'Strings.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
