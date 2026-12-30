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

  /// No description provided for @calendarProgress.
  ///
  /// In en, this message translates to:
  /// **'Calendar progress'**
  String get calendarProgress;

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
  /// **'A name, a class and a powertrain are enough to start. Everything else can wait.'**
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

  /// No description provided for @expenseAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get expenseAmount;

  /// No description provided for @expenseCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get expenseCategory;

  /// No description provided for @expenseLabel.
  ///
  /// In en, this message translates to:
  /// **'Custom label (optional)'**
  String get expenseLabel;

  /// No description provided for @expenseFrequent.
  ///
  /// In en, this message translates to:
  /// **'Frequent choices'**
  String get expenseFrequent;

  /// No description provided for @expenseParking.
  ///
  /// In en, this message translates to:
  /// **'Parking'**
  String get expenseParking;

  /// No description provided for @expenseInsurance.
  ///
  /// In en, this message translates to:
  /// **'Insurance'**
  String get expenseInsurance;

  /// No description provided for @expenseRegistrationTax.
  ///
  /// In en, this message translates to:
  /// **'Registration and tax'**
  String get expenseRegistrationTax;

  /// No description provided for @expenseTolls.
  ///
  /// In en, this message translates to:
  /// **'Tolls'**
  String get expenseTolls;

  /// No description provided for @expenseWashing.
  ///
  /// In en, this message translates to:
  /// **'Washing and detailing'**
  String get expenseWashing;

  /// No description provided for @expenseAccessories.
  ///
  /// In en, this message translates to:
  /// **'Accessories'**
  String get expenseAccessories;

  /// No description provided for @expenseFines.
  ///
  /// In en, this message translates to:
  /// **'Fines'**
  String get expenseFines;

  /// No description provided for @expenseOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get expenseOther;

  /// No description provided for @saveExpense.
  ///
  /// In en, this message translates to:
  /// **'Save expense'**
  String get saveExpense;

  /// No description provided for @expenseReading.
  ///
  /// In en, this message translates to:
  /// **'Odometer (optional)'**
  String get expenseReading;

  /// No description provided for @expenseAmountInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an amount with up to 14 whole digits and 3 decimal places.'**
  String get expenseAmountInvalid;

  /// No description provided for @expenseLabelInvalid.
  ///
  /// In en, this message translates to:
  /// **'Use up to 80 characters.'**
  String get expenseLabelInvalid;

  /// No description provided for @expenseNoteInvalid.
  ///
  /// In en, this message translates to:
  /// **'Use up to 5,000 characters.'**
  String get expenseNoteInvalid;

  /// No description provided for @expenseFailed.
  ///
  /// In en, this message translates to:
  /// **'Expense not saved. Free some space or remove a file, then try again.'**
  String get expenseFailed;

  /// No description provided for @expenseCurrencyChanged.
  ///
  /// In en, this message translates to:
  /// **'The garage currency changed. This payment remains on this device in its original currency.'**
  String get expenseCurrencyChanged;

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

  /// No description provided for @observationText.
  ///
  /// In en, this message translates to:
  /// **'Observation'**
  String get observationText;

  /// No description provided for @saveNote.
  ///
  /// In en, this message translates to:
  /// **'Save note'**
  String get saveNote;

  /// No description provided for @noteMissing.
  ///
  /// In en, this message translates to:
  /// **'Write an observation.'**
  String get noteMissing;

  /// No description provided for @noteLength.
  ///
  /// In en, this message translates to:
  /// **'Limit the observation to 5000 characters and each tag to 100.'**
  String get noteLength;

  /// No description provided for @relatedOptional.
  ///
  /// In en, this message translates to:
  /// **'Related record (optional)'**
  String get relatedOptional;

  /// No description provided for @noLink.
  ///
  /// In en, this message translates to:
  /// **'No link'**
  String get noLink;

  /// No description provided for @relatedRecord.
  ///
  /// In en, this message translates to:
  /// **'Related record'**
  String get relatedRecord;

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
  /// **'Example figures. This browser keeps these choices for your account.'**
  String get exampleNote;

  /// No description provided for @administration.
  ///
  /// In en, this message translates to:
  /// **'Administration'**
  String get administration;

  /// No description provided for @administrationHint.
  ///
  /// In en, this message translates to:
  /// **'Users, installation settings and health'**
  String get administrationHint;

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

  /// No description provided for @registrationClosed.
  ///
  /// In en, this message translates to:
  /// **'New accounts are closed here. Ask the person who runs Odometrix to add you.'**
  String get registrationClosed;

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

  /// No description provided for @vehicles.
  ///
  /// In en, this message translates to:
  /// **'Vehicles'**
  String get vehicles;

  /// No description provided for @addVehicle.
  ///
  /// In en, this message translates to:
  /// **'Add vehicle'**
  String get addVehicle;

  /// No description provided for @manageVehicles.
  ///
  /// In en, this message translates to:
  /// **'Manage vehicles'**
  String get manageVehicles;

  /// No description provided for @noActiveVehicles.
  ///
  /// In en, this message translates to:
  /// **'No active vehicles'**
  String get noActiveVehicles;

  /// No description provided for @noActiveVehiclesHelp.
  ///
  /// In en, this message translates to:
  /// **'Restore an archived vehicle or add another one.'**
  String get noActiveVehiclesHelp;

  /// No description provided for @openingVehicles.
  ///
  /// In en, this message translates to:
  /// **'Opening your vehicles…'**
  String get openingVehicles;

  /// No description provided for @vehiclesUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can’t open your vehicles. Check your connection.'**
  String get vehiclesUnreachable;

  /// No description provided for @vehicleGone.
  ///
  /// In en, this message translates to:
  /// **'This vehicle isn’t in your garage.'**
  String get vehicleGone;

  /// No description provided for @addNeedsVehicle.
  ///
  /// In en, this message translates to:
  /// **'Every record belongs to a vehicle, so add one first.'**
  String get addNeedsVehicle;

  /// No description provided for @changeVehicle.
  ///
  /// In en, this message translates to:
  /// **'Change vehicle'**
  String get changeVehicle;

  /// No description provided for @car.
  ///
  /// In en, this message translates to:
  /// **'Car'**
  String get car;

  /// No description provided for @motorcycle.
  ///
  /// In en, this message translates to:
  /// **'Motorcycle'**
  String get motorcycle;

  /// No description provided for @combustion.
  ///
  /// In en, this message translates to:
  /// **'Combustion'**
  String get combustion;

  /// No description provided for @hybrid.
  ///
  /// In en, this message translates to:
  /// **'Hybrid'**
  String get hybrid;

  /// No description provided for @plugInHybrid.
  ///
  /// In en, this message translates to:
  /// **'Plug-in hybrid'**
  String get plugInHybrid;

  /// No description provided for @batteryElectric.
  ///
  /// In en, this message translates to:
  /// **'Battery electric'**
  String get batteryElectric;

  /// No description provided for @noOdometer.
  ///
  /// In en, this message translates to:
  /// **'No odometer reading yet'**
  String get noOdometer;

  /// No description provided for @recentActivity.
  ///
  /// In en, this message translates to:
  /// **'Recent activity'**
  String get recentActivity;

  /// No description provided for @homeMetrics.
  ///
  /// In en, this message translates to:
  /// **'Home metrics'**
  String get homeMetrics;

  /// No description provided for @recordedRate.
  ///
  /// In en, this message translates to:
  /// **'Recorded cost/{unit}'**
  String recordedRate(String unit);

  /// No description provided for @homeReading.
  ///
  /// In en, this message translates to:
  /// **'Add a new odometer reading to measure distance this month.'**
  String get homeReading;

  /// No description provided for @homePending.
  ///
  /// In en, this message translates to:
  /// **'Includes changes waiting to sync.'**
  String get homePending;

  /// No description provided for @monthlySpend.
  ///
  /// In en, this message translates to:
  /// **'Monthly spending'**
  String get monthlySpend;

  /// No description provided for @vehicleEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing logged yet'**
  String get vehicleEmptyTitle;

  /// No description provided for @vehicleEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your first record starts this vehicle’s history. A fill-up without an odometer reading counts too.'**
  String get vehicleEmpty;

  /// No description provided for @vehicleProfile.
  ///
  /// In en, this message translates to:
  /// **'Vehicle profile'**
  String get vehicleProfile;

  /// No description provided for @vehicleProfileHint.
  ///
  /// In en, this message translates to:
  /// **'Details, ownership and archive'**
  String get vehicleProfileHint;

  /// No description provided for @yourGarage.
  ///
  /// In en, this message translates to:
  /// **'Your garage'**
  String get yourGarage;

  /// No description provided for @currency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get currency;

  /// No description provided for @yourRole.
  ///
  /// In en, this message translates to:
  /// **'Your role'**
  String get yourRole;

  /// No description provided for @roleMember.
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get roleMember;

  /// No description provided for @roleViewer.
  ///
  /// In en, this message translates to:
  /// **'Viewer'**
  String get roleViewer;

  /// No description provided for @opening.
  ///
  /// In en, this message translates to:
  /// **'Opening…'**
  String get opening;

  /// No description provided for @garageUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can’t open your garage. Check your connection.'**
  String get garageUnreachable;

  /// No description provided for @newVehicle.
  ///
  /// In en, this message translates to:
  /// **'New vehicle'**
  String get newVehicle;

  /// No description provided for @editRecord.
  ///
  /// In en, this message translates to:
  /// **'Edit record'**
  String get editRecord;

  /// No description provided for @removeRecord.
  ///
  /// In en, this message translates to:
  /// **'Delete record'**
  String get removeRecord;

  /// No description provided for @removeRecordAsk.
  ///
  /// In en, this message translates to:
  /// **'Delete this record and its files? This can’t be undone.'**
  String get removeRecordAsk;

  /// No description provided for @recordChanged.
  ///
  /// In en, this message translates to:
  /// **'The record changed. Review it before deleting.'**
  String get recordChanged;

  /// No description provided for @editOrphan.
  ///
  /// In en, this message translates to:
  /// **'The original record is no longer available. This is your edit. It is excluded from totals.'**
  String get editOrphan;

  /// No description provided for @recordStale.
  ///
  /// In en, this message translates to:
  /// **'This record changed. Your edit is saved for review. Close to see the latest record.'**
  String get recordStale;

  /// No description provided for @recordOnline.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t confirm the change. Check your connection and try again.'**
  String get recordOnline;

  /// No description provided for @recordRefused.
  ///
  /// In en, this message translates to:
  /// **'You can’t change this record.'**
  String get recordRefused;

  /// No description provided for @recordSending.
  ///
  /// In en, this message translates to:
  /// **'Sync this record before changing it. An earlier upload may have reached the server.'**
  String get recordSending;

  /// No description provided for @reviewEdit.
  ///
  /// In en, this message translates to:
  /// **'Review my edit'**
  String get reviewEdit;

  /// No description provided for @forgetEdit.
  ///
  /// In en, this message translates to:
  /// **'Discard my edit'**
  String get forgetEdit;

  /// No description provided for @reviewNotice.
  ///
  /// In en, this message translates to:
  /// **'These are your earlier changes. Saving replaces the version you just reviewed.'**
  String get reviewNotice;

  /// No description provided for @recordInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the record and garage currency before saving.'**
  String get recordInvalid;

  /// No description provided for @recordFilesWaiting.
  ///
  /// In en, this message translates to:
  /// **'Sync or remove pending files before deleting this record.'**
  String get recordFilesWaiting;

  /// No description provided for @editVehicle.
  ///
  /// In en, this message translates to:
  /// **'Edit vehicle'**
  String get editVehicle;

  /// No description provided for @name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get name;

  /// No description provided for @nameMissing.
  ///
  /// In en, this message translates to:
  /// **'Enter a name.'**
  String get nameMissing;

  /// No description provided for @vehicleClass.
  ///
  /// In en, this message translates to:
  /// **'Class'**
  String get vehicleClass;

  /// No description provided for @classMissing.
  ///
  /// In en, this message translates to:
  /// **'Choose a class.'**
  String get classMissing;

  /// No description provided for @powertrain.
  ///
  /// In en, this message translates to:
  /// **'Powertrain'**
  String get powertrain;

  /// No description provided for @powertrainMissing.
  ///
  /// In en, this message translates to:
  /// **'Choose a powertrain.'**
  String get powertrainMissing;

  /// No description provided for @photo.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get photo;

  /// No description provided for @photoHint.
  ///
  /// In en, this message translates to:
  /// **'JPEG, PNG or WebP, up to {limit} MB. Location data is removed.'**
  String photoHint(int limit);

  /// No description provided for @addPhoto.
  ///
  /// In en, this message translates to:
  /// **'Add photo'**
  String get addPhoto;

  /// No description provided for @replacePhoto.
  ///
  /// In en, this message translates to:
  /// **'Replace photo'**
  String get replacePhoto;

  /// No description provided for @removePhoto.
  ///
  /// In en, this message translates to:
  /// **'Remove photo'**
  String get removePhoto;

  /// No description provided for @photoTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That photo is too large. Choose one up to {limit} MB and 64 megapixels.'**
  String photoTooLarge(int limit);

  /// No description provided for @photoInvalid.
  ///
  /// In en, this message translates to:
  /// **'That file can’t be used. Choose a JPEG, PNG or WebP photo.'**
  String get photoInvalid;

  /// No description provided for @specifications.
  ///
  /// In en, this message translates to:
  /// **'Specifications'**
  String get specifications;

  /// No description provided for @specificationsHint.
  ///
  /// In en, this message translates to:
  /// **'Make, model, plate and capacity'**
  String get specificationsHint;

  /// No description provided for @ownership.
  ///
  /// In en, this message translates to:
  /// **'Ownership'**
  String get ownership;

  /// No description provided for @ownershipHint.
  ///
  /// In en, this message translates to:
  /// **'Purchase and sale details'**
  String get ownershipHint;

  /// No description provided for @notes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get notes;

  /// No description provided for @make.
  ///
  /// In en, this message translates to:
  /// **'Make'**
  String get make;

  /// No description provided for @model.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get model;

  /// No description provided for @year.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get year;

  /// No description provided for @licensePlate.
  ///
  /// In en, this message translates to:
  /// **'License plate'**
  String get licensePlate;

  /// No description provided for @vin.
  ///
  /// In en, this message translates to:
  /// **'VIN or frame number'**
  String get vin;

  /// No description provided for @fuelTank.
  ///
  /// In en, this message translates to:
  /// **'Fuel tank'**
  String get fuelTank;

  /// No description provided for @batteryCapacity.
  ///
  /// In en, this message translates to:
  /// **'Battery capacity'**
  String get batteryCapacity;

  /// No description provided for @purchaseDate.
  ///
  /// In en, this message translates to:
  /// **'Purchase date'**
  String get purchaseDate;

  /// No description provided for @purchasePrice.
  ///
  /// In en, this message translates to:
  /// **'Purchase price'**
  String get purchasePrice;

  /// No description provided for @purchaseOdometer.
  ///
  /// In en, this message translates to:
  /// **'Odometer at purchase'**
  String get purchaseOdometer;

  /// No description provided for @saleDate.
  ///
  /// In en, this message translates to:
  /// **'Sale date'**
  String get saleDate;

  /// No description provided for @salePrice.
  ///
  /// In en, this message translates to:
  /// **'Sale price'**
  String get salePrice;

  /// No description provided for @saleOdometer.
  ///
  /// In en, this message translates to:
  /// **'Odometer at sale'**
  String get saleOdometer;

  /// No description provided for @notSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get notSet;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear {field}'**
  String clear(String field);

  /// No description provided for @inUnit.
  ///
  /// In en, this message translates to:
  /// **'{field} ({unit})'**
  String inUnit(String field, String unit);

  /// No description provided for @numberInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a number, such as {example}.'**
  String numberInvalid(String example);

  /// No description provided for @yearInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a year from 1885 to 2100.'**
  String get yearInvalid;

  /// No description provided for @saleBeforePurchase.
  ///
  /// In en, this message translates to:
  /// **'The sale can’t come before the purchase.'**
  String get saleBeforePurchase;

  /// No description provided for @valueRefused.
  ///
  /// In en, this message translates to:
  /// **'Check this value.'**
  String get valueRefused;

  /// No description provided for @saveVehicle.
  ///
  /// In en, this message translates to:
  /// **'Save vehicle'**
  String get saveVehicle;

  /// No description provided for @saveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get saveChanges;

  /// No description provided for @saving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get saving;

  /// No description provided for @checkFields.
  ///
  /// In en, this message translates to:
  /// **'Some fields need attention.'**
  String get checkFields;

  /// No description provided for @saveUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can’t confirm the save. Your entries are still here, and trying again won’t add a second vehicle.'**
  String get saveUnreachable;

  /// No description provided for @saveFailed.
  ///
  /// In en, this message translates to:
  /// **'Odometrix couldn’t save this. Your entries are still here. Try again.'**
  String get saveFailed;

  /// No description provided for @photoNotSaved.
  ///
  /// In en, this message translates to:
  /// **'The vehicle is saved, but its photo isn’t.'**
  String get photoNotSaved;

  /// No description provided for @repeatRecord.
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get repeatRecord;

  /// No description provided for @discardCapture.
  ///
  /// In en, this message translates to:
  /// **'Discard this draft and its files?'**
  String get discardCapture;

  /// No description provided for @draftFailed.
  ///
  /// In en, this message translates to:
  /// **'Draft not saved. Check device storage before leaving.'**
  String get draftFailed;

  /// No description provided for @draftExists.
  ///
  /// In en, this message translates to:
  /// **'Finish the existing draft for this vehicle first.'**
  String get draftExists;

  /// No description provided for @draftRestored.
  ///
  /// In en, this message translates to:
  /// **'These are your unsaved changes from before.'**
  String get draftRestored;

  /// No description provided for @startOver.
  ///
  /// In en, this message translates to:
  /// **'Start over'**
  String get startOver;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @archiveVehicle.
  ///
  /// In en, this message translates to:
  /// **'Archive vehicle'**
  String get archiveVehicle;

  /// No description provided for @archiveHint.
  ///
  /// In en, this message translates to:
  /// **'Hides it from Home, the selector and Add. Its history is kept.'**
  String get archiveHint;

  /// No description provided for @restoreVehicle.
  ///
  /// In en, this message translates to:
  /// **'Restore vehicle'**
  String get restoreVehicle;

  /// No description provided for @archived.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get archived;

  /// No description provided for @archivedOn.
  ///
  /// In en, this message translates to:
  /// **'Archived on {date}. Its history is kept, and nothing new can be logged until you restore it.'**
  String archivedOn(String date);

  /// No description provided for @changeFailed.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix, so nothing changed. Try again.'**
  String get changeFailed;

  /// No description provided for @permanentDeletion.
  ///
  /// In en, this message translates to:
  /// **'Permanent deletion'**
  String get permanentDeletion;

  /// No description provided for @permanentDeletionHelp.
  ///
  /// In en, this message translates to:
  /// **'Removes this vehicle and everything it holds. Archive it instead to keep its history.'**
  String get permanentDeletionHelp;

  /// No description provided for @activeCount.
  ///
  /// In en, this message translates to:
  /// **'{count} active'**
  String activeCount(int count);

  /// No description provided for @archivedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} archived'**
  String archivedCount(int count);

  /// No description provided for @sharedDeviceChoice.
  ///
  /// In en, this message translates to:
  /// **'This is a shared device'**
  String get sharedDeviceChoice;

  /// No description provided for @sharedDeviceHint.
  ///
  /// In en, this message translates to:
  /// **'Signs you out sooner when nobody is using it.'**
  String get sharedDeviceHint;

  /// No description provided for @recoverTitle.
  ///
  /// In en, this message translates to:
  /// **'Recover access'**
  String get recoverTitle;

  /// No description provided for @recoverHelp.
  ///
  /// In en, this message translates to:
  /// **'This link signs you in once as an administrator. It’s used up when you continue, and that session ends sooner than usual.'**
  String get recoverHelp;

  /// No description provided for @recoverUse.
  ///
  /// In en, this message translates to:
  /// **'Use recovery link'**
  String get recoverUse;

  /// No description provided for @recoverUsing.
  ///
  /// In en, this message translates to:
  /// **'Opening Odometrix…'**
  String get recoverUsing;

  /// No description provided for @recoverInvalid.
  ///
  /// In en, this message translates to:
  /// **'This recovery link has expired or was already used. Ask the person who runs Odometrix for a new one.'**
  String get recoverInvalid;

  /// No description provided for @goToSignIn.
  ///
  /// In en, this message translates to:
  /// **'Go to sign in'**
  String get goToSignIn;

  /// No description provided for @sessions.
  ///
  /// In en, this message translates to:
  /// **'Sessions and security'**
  String get sessions;

  /// No description provided for @sessionsHint.
  ///
  /// In en, this message translates to:
  /// **'Signed-in devices and your password'**
  String get sessionsHint;

  /// No description provided for @signedInDevices.
  ///
  /// In en, this message translates to:
  /// **'Signed-in devices'**
  String get signedInDevices;

  /// No description provided for @openingSessions.
  ///
  /// In en, this message translates to:
  /// **'Opening your devices…'**
  String get openingSessions;

  /// No description provided for @sessionsUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can’t open your devices. Check your connection.'**
  String get sessionsUnreachable;

  /// No description provided for @thisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get thisDevice;

  /// No description provided for @sharedDevice.
  ///
  /// In en, this message translates to:
  /// **'Shared device'**
  String get sharedDevice;

  /// No description provided for @unknownDevice.
  ///
  /// In en, this message translates to:
  /// **'Unknown device'**
  String get unknownDevice;

  /// No description provided for @browserOn.
  ///
  /// In en, this message translates to:
  /// **'{browser} on {system}'**
  String browserOn(String browser, String system);

  /// No description provided for @recoveryLink.
  ///
  /// In en, this message translates to:
  /// **'Recovery link'**
  String get recoveryLink;

  /// No description provided for @activeNow.
  ///
  /// In en, this message translates to:
  /// **'Active now'**
  String get activeNow;

  /// No description provided for @lastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last seen {when}'**
  String lastSeen(String when);

  /// No description provided for @endSession.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get endSession;

  /// No description provided for @endSessionOf.
  ///
  /// In en, this message translates to:
  /// **'Sign out {device}'**
  String endSessionOf(String device);

  /// No description provided for @sessionEndedThere.
  ///
  /// In en, this message translates to:
  /// **'{device} is signed out.'**
  String sessionEndedThere(String device);

  /// No description provided for @endOtherSessions.
  ///
  /// In en, this message translates to:
  /// **'Sign out other devices'**
  String get endOtherSessions;

  /// No description provided for @otherSessionsEnded.
  ///
  /// In en, this message translates to:
  /// **'Your other devices are signed out.'**
  String get otherSessionsEnded;

  /// No description provided for @onlyThisDevice.
  ///
  /// In en, this message translates to:
  /// **'You’re signed in on this device only.'**
  String get onlyThisDevice;

  /// No description provided for @changePassword.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get changePassword;

  /// No description provided for @newPassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get newPassword;

  /// No description provided for @newPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'At least 12 characters. Avoid your name and common passwords.'**
  String get newPasswordHint;

  /// No description provided for @newPasswordRefused.
  ///
  /// In en, this message translates to:
  /// **'Choose a longer, less common password.'**
  String get newPasswordRefused;

  /// No description provided for @alsoEndOthers.
  ///
  /// In en, this message translates to:
  /// **'Sign out other devices too'**
  String get alsoEndOthers;

  /// No description provided for @passwordChanged.
  ///
  /// In en, this message translates to:
  /// **'Your password is changed.'**
  String get passwordChanged;

  /// No description provided for @confirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm it’s you'**
  String get confirmTitle;

  /// No description provided for @confirmPasswordHelp.
  ///
  /// In en, this message translates to:
  /// **'Enter your password again to continue. Nothing changes until you do.'**
  String get confirmPasswordHelp;

  /// No description provided for @confirmContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get confirmContinue;

  /// No description provided for @confirming.
  ///
  /// In en, this message translates to:
  /// **'Confirming…'**
  String get confirming;

  /// No description provided for @confirmWrong.
  ///
  /// In en, this message translates to:
  /// **'That password isn’t right. Try again.'**
  String get confirmWrong;

  /// No description provided for @confirmWith.
  ///
  /// In en, this message translates to:
  /// **'Confirm with {provider}'**
  String confirmWith(String provider);

  /// No description provided for @confirmWithHelp.
  ///
  /// In en, this message translates to:
  /// **'{provider} asks you to sign in again, then brings you back here.'**
  String confirmWithHelp(String provider);

  /// No description provided for @confirmImpossible.
  ///
  /// In en, this message translates to:
  /// **'This session can’t be confirmed again. Ask the person who runs Odometrix for a new recovery link.'**
  String get confirmImpossible;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @confirmed.
  ///
  /// In en, this message translates to:
  /// **'You’re confirmed. Choose what you wanted to do again.'**
  String get confirmed;

  /// No description provided for @confirmCancelled.
  ///
  /// In en, this message translates to:
  /// **'You didn’t confirm, so nothing changed.'**
  String get confirmCancelled;

  /// No description provided for @confirmDifferent.
  ///
  /// In en, this message translates to:
  /// **'That was a different {provider} account. You’re still signed in here, and nothing changed.'**
  String confirmDifferent(String provider);

  /// No description provided for @deletePermanently.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently'**
  String get deletePermanently;

  /// No description provided for @deleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String deleteTitle(String name);

  /// No description provided for @deleteWarning.
  ///
  /// In en, this message translates to:
  /// **'{name}, its records, documents and photo are removed for good. This can’t be undone.'**
  String deleteWarning(String name);

  /// No description provided for @deleteVehicle.
  ///
  /// In en, this message translates to:
  /// **'Delete {name} permanently'**
  String deleteVehicle(String name);

  /// No description provided for @deleting.
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get deleting;

  /// No description provided for @keepVehicle.
  ///
  /// In en, this message translates to:
  /// **'Keep {name}'**
  String keepVehicle(String name);

  /// No description provided for @deleteUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Can’t confirm that {name} is deleted. Check your connection and try again.'**
  String deleteUnconfirmed(String name);

  /// No description provided for @odometerReading.
  ///
  /// In en, this message translates to:
  /// **'Odometer reading'**
  String get odometerReading;

  /// No description provided for @reading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get reading;

  /// No description provided for @readingMissing.
  ///
  /// In en, this message translates to:
  /// **'Enter the reading on the odometer.'**
  String get readingMissing;

  /// No description provided for @readingTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Enter at most {largest}.'**
  String readingTooLarge(String largest);

  /// No description provided for @dateAndTime.
  ///
  /// In en, this message translates to:
  /// **'Date and time'**
  String get dateAndTime;

  /// No description provided for @inFuture.
  ///
  /// In en, this message translates to:
  /// **'Choose a time that has passed.'**
  String get inFuture;

  /// No description provided for @noteOptional.
  ///
  /// In en, this message translates to:
  /// **'Note (optional)'**
  String get noteOptional;

  /// No description provided for @saveReading.
  ///
  /// In en, this message translates to:
  /// **'Save reading'**
  String get saveReading;

  /// No description provided for @meterQuestion.
  ///
  /// In en, this message translates to:
  /// **'Odometer replaced or rolled over?'**
  String get meterQuestion;

  /// No description provided for @meterSame.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get meterSame;

  /// No description provided for @meterReplaced.
  ///
  /// In en, this message translates to:
  /// **'Replaced'**
  String get meterReplaced;

  /// No description provided for @meterRolledOver.
  ///
  /// In en, this message translates to:
  /// **'Rolled over'**
  String get meterRolledOver;

  /// No description provided for @readingNew.
  ///
  /// In en, this message translates to:
  /// **'Reading on the new odometer'**
  String get readingNew;

  /// No description provided for @oldEnd.
  ///
  /// In en, this message translates to:
  /// **'Last reading of the old odometer ({unit})'**
  String oldEnd(String unit);

  /// No description provided for @oldEndHelp.
  ///
  /// In en, this message translates to:
  /// **'Leave it empty if nobody noted it. The distance up to the change then stays unknown.'**
  String get oldEndHelp;

  /// No description provided for @rollsOverAt.
  ///
  /// In en, this message translates to:
  /// **'Rolls over at ({unit})'**
  String rollsOverAt(String unit);

  /// No description provided for @rollsOverHelp.
  ///
  /// In en, this message translates to:
  /// **'One more than the highest number it can show.'**
  String get rollsOverHelp;

  /// No description provided for @rollsOverMissing.
  ///
  /// In en, this message translates to:
  /// **'Enter the number at which the odometer starts again.'**
  String get rollsOverMissing;

  /// No description provided for @rollsOverLow.
  ///
  /// In en, this message translates to:
  /// **'Enter a number above the reading.'**
  String get rollsOverLow;

  /// No description provided for @readingBelow.
  ///
  /// In en, this message translates to:
  /// **'Lower than the {reading} of {moment}. Check the number and the date, or say below if the odometer was replaced or rolled over.'**
  String readingBelow(String reading, String moment);

  /// No description provided for @readingAbove.
  ///
  /// In en, this message translates to:
  /// **'Higher than the {reading} of {moment}. Check the number and the date.'**
  String readingAbove(String reading, String moment);

  /// No description provided for @changeBelow.
  ///
  /// In en, this message translates to:
  /// **'The odometer already showed {reading} on {moment}. Check the numbers and the date.'**
  String changeBelow(String reading, String moment);

  /// No description provided for @saveAnyway.
  ///
  /// In en, this message translates to:
  /// **'Save anyway'**
  String get saveAnyway;

  /// No description provided for @vehicleDistance.
  ///
  /// In en, this message translates to:
  /// **'Vehicle distance'**
  String get vehicleDistance;

  /// No description provided for @atLeast.
  ///
  /// In en, this message translates to:
  /// **'At least {distance}'**
  String atLeast(String distance);

  /// No description provided for @distanceUnknown.
  ///
  /// In en, this message translates to:
  /// **'Some distance is unknown. History shows where.'**
  String get distanceUnknown;

  /// No description provided for @distanceThen.
  ///
  /// In en, this message translates to:
  /// **'Vehicle distance {distance}'**
  String distanceThen(String distance);

  /// No description provided for @distanceThenAtLeast.
  ///
  /// In en, this message translates to:
  /// **'Vehicle distance at least {distance}'**
  String distanceThenAtLeast(String distance);

  /// No description provided for @replacedAt.
  ///
  /// In en, this message translates to:
  /// **'Odometer replaced. The old one ended at {reading}.'**
  String replacedAt(String reading);

  /// No description provided for @replaced.
  ///
  /// In en, this message translates to:
  /// **'Odometer replaced.'**
  String get replaced;

  /// No description provided for @rolledOverAt.
  ///
  /// In en, this message translates to:
  /// **'Rolled over at {reading}.'**
  String rolledOverAt(String reading);

  /// No description provided for @problemOutOfLine.
  ///
  /// In en, this message translates to:
  /// **'Doesn’t fit the readings around it, so it isn’t counted.'**
  String get problemOutOfLine;

  /// No description provided for @problemDrop.
  ///
  /// In en, this message translates to:
  /// **'Lower than the reading before it. The distance in between is unknown.'**
  String get problemDrop;

  /// No description provided for @problemChange.
  ///
  /// In en, this message translates to:
  /// **'The odometer already showed more than that. The distance in between is unknown.'**
  String get problemChange;

  /// No description provided for @problemEnd.
  ///
  /// In en, this message translates to:
  /// **'The old odometer’s last reading is missing, so the distance up to here is unknown.'**
  String get problemEnd;

  /// No description provided for @vehicleMissing.
  ///
  /// In en, this message translates to:
  /// **'Choose a vehicle.'**
  String get vehicleMissing;

  /// No description provided for @notSavedHere.
  ///
  /// In en, this message translates to:
  /// **'Not saved. This device couldn’t store the reading. Your entries are still here. Free some space, then try again.'**
  String get notSavedHere;

  /// No description provided for @storageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This browser can’t store records safely, so nothing can be saved here. Free some space, update the browser or leave private browsing, then try again.'**
  String get storageUnavailable;

  /// No description provided for @undoSave.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undoSave;

  /// No description provided for @entryRemoved.
  ///
  /// In en, this message translates to:
  /// **'Entry removed'**
  String get entryRemoved;

  /// No description provided for @undoUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t confirm removal. Check History after syncing.'**
  String get undoUnconfirmed;

  /// No description provided for @savedHere.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device'**
  String get savedHere;

  /// No description provided for @saved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get saved;

  /// No description provided for @pending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get pending;

  /// No description provided for @notAccepted.
  ///
  /// In en, this message translates to:
  /// **'Not accepted'**
  String get notAccepted;

  /// No description provided for @refusedArchived.
  ///
  /// In en, this message translates to:
  /// **'This vehicle is archived. Restore it, then sync again.'**
  String get refusedArchived;

  /// No description provided for @refusedAccess.
  ///
  /// In en, this message translates to:
  /// **'You can no longer add records to this garage.'**
  String get refusedAccess;

  /// No description provided for @refusedConflict.
  ///
  /// In en, this message translates to:
  /// **'The server already has a different record under this one’s ID.'**
  String get refusedConflict;

  /// No description provided for @refusedOther.
  ///
  /// In en, this message translates to:
  /// **'The server didn’t accept this record. It’s still on this device.'**
  String get refusedOther;

  /// No description provided for @historyUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Can’t open the records on this device.'**
  String get historyUnreadable;

  /// No description provided for @historyUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix, so your earlier records aren’t here yet.'**
  String get historyUnreachable;

  /// No description provided for @openingRecords.
  ///
  /// In en, this message translates to:
  /// **'Opening your records…'**
  String get openingRecords;

  /// No description provided for @syncStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Sync and storage'**
  String get syncStorageTitle;

  /// No description provided for @pendingRecords.
  ///
  /// In en, this message translates to:
  /// **'Unsynced records'**
  String get pendingRecords;

  /// No description provided for @pendingFiles.
  ///
  /// In en, this message translates to:
  /// **'Unsynced files'**
  String get pendingFiles;

  /// No description provided for @pendingDrafts.
  ///
  /// In en, this message translates to:
  /// **'Drafts and edits'**
  String get pendingDrafts;

  /// No description provided for @cachedFiles.
  ///
  /// In en, this message translates to:
  /// **'Cached files'**
  String get cachedFiles;

  /// No description provided for @clearCopies.
  ///
  /// In en, this message translates to:
  /// **'Clear cached data'**
  String get clearCopies;

  /// No description provided for @clearHelp.
  ///
  /// In en, this message translates to:
  /// **'Sync again to restore offline history. Drafts, edits and unsynced records and files stay here.'**
  String get clearHelp;

  /// No description provided for @clearDone.
  ///
  /// In en, this message translates to:
  /// **'Cached data cleared. Sync to refresh your history.'**
  String get clearDone;

  /// No description provided for @clearFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t clear all copies. Your unsynced work is safe. Try again.'**
  String get clearFailed;

  /// No description provided for @cleanupFailed.
  ///
  /// In en, this message translates to:
  /// **'Signed out, but some data may remain on this device. Sign in with the same account to review it.'**
  String get cleanupFailed;

  /// No description provided for @pendingWarning.
  ///
  /// In en, this message translates to:
  /// **'Some work is only on this device. Sync sends saved records and files. Drafts and proposed edits need your review.'**
  String get pendingWarning;

  /// No description provided for @syncSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sync and sign out'**
  String get syncSignOut;

  /// No description provided for @exportPending.
  ///
  /// In en, this message translates to:
  /// **'Export unsynced work'**
  String get exportPending;

  /// No description provided for @exportCheck.
  ///
  /// In en, this message translates to:
  /// **'Check your private JSON download before discarding anything. The app can’t import it.'**
  String get exportCheck;

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'The server couldn’t make this file. Nothing was saved. Try again later.'**
  String get exportFailed;

  /// No description provided for @discardSignOut.
  ///
  /// In en, this message translates to:
  /// **'Discard and sign out'**
  String get discardSignOut;

  /// No description provided for @discardWarning.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete the drafts, edits and unsynced copies on this device? Anything already sent stays on the server.'**
  String get discardWarning;

  /// No description provided for @confirmDiscardSignOut.
  ///
  /// In en, this message translates to:
  /// **'Delete local work and sign out'**
  String get confirmDiscardSignOut;

  /// No description provided for @sync.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get sync;

  /// No description provided for @syncStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get syncStatus;

  /// No description provided for @syncOffline.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix'**
  String get syncOffline;

  /// No description provided for @syncStorage.
  ///
  /// In en, this message translates to:
  /// **'This device’s storage failed'**
  String get syncStorage;

  /// No description provided for @syncVersion.
  ///
  /// In en, this message translates to:
  /// **'Another version is open'**
  String get syncVersion;

  /// No description provided for @syncLabelVersion.
  ///
  /// In en, this message translates to:
  /// **'Sync: another version is open'**
  String get syncLabelVersion;

  /// No description provided for @otherVersion.
  ///
  /// In en, this message translates to:
  /// **'Another version of Odometrix has this device’s records open or changed them last. Close its other windows, then reopen it while online. Nothing was removed.'**
  String get otherVersion;

  /// No description provided for @notSavedVersion.
  ///
  /// In en, this message translates to:
  /// **'Not saved. Another version of Odometrix has this device’s records open or changed them last. Close its other windows, then reopen it while online.'**
  String get notSavedVersion;

  /// No description provided for @unreadableEntry.
  ///
  /// In en, this message translates to:
  /// **'Entry from another version'**
  String get unreadableEntry;

  /// No description provided for @unreadableHelp.
  ///
  /// In en, this message translates to:
  /// **'This version of Odometrix can’t read it, so it was not sent. It stays on this device and goes out by itself once a version that knows it opens. Export keeps a copy with its files.'**
  String get unreadableHelp;

  /// No description provided for @syncDone.
  ///
  /// In en, this message translates to:
  /// **'Everything is synced'**
  String get syncDone;

  /// No description provided for @syncWaiting.
  ///
  /// In en, this message translates to:
  /// **'Not synced yet'**
  String get syncWaiting;

  /// No description provided for @syncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncing;

  /// No description provided for @syncCount.
  ///
  /// In en, this message translates to:
  /// **'Waiting to sync'**
  String get syncCount;

  /// No description provided for @syncRefusedCount.
  ///
  /// In en, this message translates to:
  /// **'Not accepted'**
  String get syncRefusedCount;

  /// No description provided for @syncLast.
  ///
  /// In en, this message translates to:
  /// **'Last synced'**
  String get syncLast;

  /// No description provided for @never.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get never;

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// No description provided for @syncSafe.
  ///
  /// In en, this message translates to:
  /// **'What’s waiting is safe on this device and goes out by itself once the connection returns.'**
  String get syncSafe;

  /// No description provided for @syncRefusedHelp.
  ///
  /// In en, this message translates to:
  /// **'The record or file itself shows why it wasn’t accepted.'**
  String get syncRefusedHelp;

  /// No description provided for @syncLabel.
  ///
  /// In en, this message translates to:
  /// **'Sync: {count} waiting'**
  String syncLabel(int count);

  /// No description provided for @syncLabelRefused.
  ///
  /// In en, this message translates to:
  /// **'Sync: {count} not accepted'**
  String syncLabelRefused(int count);

  /// No description provided for @syncLabelStorage.
  ///
  /// In en, this message translates to:
  /// **'Sync: this device’s storage failed'**
  String get syncLabelStorage;

  /// No description provided for @syncLabelOffline.
  ///
  /// In en, this message translates to:
  /// **'Sync: can’t reach Odometrix'**
  String get syncLabelOffline;

  /// No description provided for @copyLocked.
  ///
  /// In en, this message translates to:
  /// **'This device hasn’t reached Odometrix for too long, so its copy of your garage is locked. Connect to open it. Unsynced records are kept.'**
  String get copyLocked;

  /// No description provided for @vehiclesNotHere.
  ///
  /// In en, this message translates to:
  /// **'Your vehicles aren’t on this device yet. Connect to Odometrix once, and they open without it from then on.'**
  String get vehiclesNotHere;

  /// No description provided for @partial.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get partial;

  /// No description provided for @recordsAway.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record isn’t on this device} other{{count} records aren’t on this device}}'**
  String recordsAway(int count);

  /// No description provided for @recordCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record} other{{count} records}}'**
  String recordCount(int count);

  /// No description provided for @counted.
  ///
  /// In en, this message translates to:
  /// **'Counted {when}.'**
  String counted(String when);

  /// No description provided for @archivedOnDemand.
  ///
  /// In en, this message translates to:
  /// **'Archived vehicles load when you ask.'**
  String get archivedOnDemand;

  /// No description provided for @archivedUncounted.
  ///
  /// In en, this message translates to:
  /// **'Records of archived vehicles aren’t on this device, so some months may be partial.'**
  String get archivedUncounted;

  /// No description provided for @archivedLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix. {name}’s records load once you’re connected.'**
  String archivedLoadFailed(String name);

  /// No description provided for @recordsNotHere.
  ///
  /// In en, this message translates to:
  /// **'These records aren’t on this device yet. Connect to Odometrix to load them.'**
  String get recordsNotHere;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loading;

  /// No description provided for @storageKept.
  ///
  /// In en, this message translates to:
  /// **'Protected'**
  String get storageKept;

  /// No description provided for @storageEvictable.
  ///
  /// In en, this message translates to:
  /// **'The browser may clear it'**
  String get storageEvictable;

  /// No description provided for @storage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get storage;

  /// No description provided for @syncCopy.
  ///
  /// In en, this message translates to:
  /// **'Until Odometrix answers, you see this device’s copy from the last sync.'**
  String get syncCopy;

  /// No description provided for @files.
  ///
  /// In en, this message translates to:
  /// **'Receipts and documents'**
  String get files;

  /// No description provided for @filesOptional.
  ///
  /// In en, this message translates to:
  /// **'Receipts and documents (optional)'**
  String get filesOptional;

  /// No description provided for @filesHint.
  ///
  /// In en, this message translates to:
  /// **'Photos and PDFs, up to {limit} MB each. Location data is removed from photos.'**
  String filesHint(int limit);

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get takePhoto;

  /// No description provided for @chooseFiles.
  ///
  /// In en, this message translates to:
  /// **'Choose files'**
  String get chooseFiles;

  /// No description provided for @photoFile.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get photoFile;

  /// No description provided for @fileNotUsable.
  ///
  /// In en, this message translates to:
  /// **'“{name}” isn’t a photo or a PDF.'**
  String fileNotUsable(String name);

  /// No description provided for @fileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is larger than {limit} MB.'**
  String fileTooLarge(String name, int limit);

  /// No description provided for @filesUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Those files couldn’t be read. Choose them again.'**
  String get filesUnreadable;

  /// No description provided for @openFile.
  ///
  /// In en, this message translates to:
  /// **'Open {name}'**
  String openFile(String name);

  /// No description provided for @removeFile.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String removeFile(String name);

  /// No description provided for @removeFileAsk.
  ///
  /// In en, this message translates to:
  /// **'Remove “{name}” for good?'**
  String removeFileAsk(String name);

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @removing.
  ///
  /// In en, this message translates to:
  /// **'Removing…'**
  String get removing;

  /// No description provided for @keep.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get keep;

  /// No description provided for @removeFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix, so this file wasn’t removed. Try again.'**
  String get removeFileFailed;

  /// No description provided for @removeFileRefused.
  ///
  /// In en, this message translates to:
  /// **'You can’t remove files from this garage.'**
  String get removeFileRefused;

  /// No description provided for @fileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}'**
  String fileCount(int count);

  /// No description provided for @documents.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get documents;

  /// No description provided for @documentsHint.
  ///
  /// In en, this message translates to:
  /// **'Registration, insurance and other papers of this vehicle.'**
  String get documentsHint;

  /// No description provided for @notStored.
  ///
  /// In en, this message translates to:
  /// **'Not stored'**
  String get notStored;

  /// No description provided for @filesNotStored.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This device couldn’t store 1 file. Free some space, then try again.} other{This device couldn’t store {count} files. Free some space, then try again.}}'**
  String filesNotStored(int count);

  /// No description provided for @notSavedWithFiles.
  ///
  /// In en, this message translates to:
  /// **'Not saved. This device couldn’t store the reading and its files. Your entries are still here. Free some space or remove a file, then try again.'**
  String get notSavedWithFiles;

  /// No description provided for @fileRefused.
  ///
  /// In en, this message translates to:
  /// **'The server didn’t accept this file. It’s still on this device.'**
  String get fileRefused;

  /// No description provided for @fileRefusedAccess.
  ///
  /// In en, this message translates to:
  /// **'You can no longer add files to this garage.'**
  String get fileRefusedAccess;

  /// No description provided for @fileRefusedLarge.
  ///
  /// In en, this message translates to:
  /// **'The server doesn’t take files this large. It’s still on this device.'**
  String get fileRefusedLarge;

  /// No description provided for @fileLost.
  ///
  /// In en, this message translates to:
  /// **'This device lost the file before it could be sent. Remove it and add it again.'**
  String get fileLost;

  /// No description provided for @openingFile.
  ///
  /// In en, this message translates to:
  /// **'Opening the file…'**
  String get openingFile;

  /// No description provided for @fileAway.
  ///
  /// In en, this message translates to:
  /// **'This file isn’t on this device, and Odometrix can’t be reached.'**
  String get fileAway;

  /// No description provided for @fileGone.
  ///
  /// In en, this message translates to:
  /// **'This file isn’t in your garage any more.'**
  String get fileGone;

  /// No description provided for @fileNoPreview.
  ///
  /// In en, this message translates to:
  /// **'This file can’t be shown here. Save a copy to open it in another app.'**
  String get fileNoPreview;

  /// No description provided for @saveCopy.
  ///
  /// In en, this message translates to:
  /// **'Save a copy'**
  String get saveCopy;

  /// No description provided for @pageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {count}'**
  String pageOf(int page, int count);

  /// No description provided for @previousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get previousPage;

  /// No description provided for @nextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get nextPage;

  /// No description provided for @recordGone.
  ///
  /// In en, this message translates to:
  /// **'This record isn’t on this device.'**
  String get recordGone;

  /// No description provided for @maintenanceAll.
  ///
  /// In en, this message translates to:
  /// **'All tasks'**
  String get maintenanceAll;

  /// No description provided for @maintenanceEmpty.
  ///
  /// In en, this message translates to:
  /// **'Service frequency'**
  String get maintenanceEmpty;

  /// No description provided for @maintenanceNoVisits.
  ///
  /// In en, this message translates to:
  /// **'No matching visits on this device for this period.'**
  String get maintenanceNoVisits;

  /// No description provided for @maintenanceInvoices.
  ///
  /// In en, this message translates to:
  /// **'Recorded invoice totals'**
  String get maintenanceInvoices;

  /// No description provided for @maintenanceWhole.
  ///
  /// In en, this message translates to:
  /// **'Includes the entire invoice for each matching visit.'**
  String get maintenanceWhole;

  /// No description provided for @maintenanceVisits.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 visit} other{{count} visits}}'**
  String maintenanceVisits(int count);

  /// No description provided for @maintenanceUnknown.
  ///
  /// In en, this message translates to:
  /// **'Missing totals · {count}'**
  String maintenanceUnknown(int count);

  /// No description provided for @maintenanceSince.
  ///
  /// In en, this message translates to:
  /// **'Last visit on {date}'**
  String maintenanceSince(Object date);

  /// No description provided for @maintenanceElapsed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String maintenanceElapsed(int count);

  /// No description provided for @maintenanceThrough.
  ///
  /// In en, this message translates to:
  /// **'{value} through {date}'**
  String maintenanceThrough(Object date, Object value);

  /// No description provided for @maintenancePrevious.
  ///
  /// In en, this message translates to:
  /// **'Since previous visit · {interval}'**
  String maintenancePrevious(Object interval);

  /// No description provided for @maintenanceFrequency.
  ///
  /// In en, this message translates to:
  /// **'Visits'**
  String get maintenanceFrequency;

  /// No description provided for @maintenanceTrend.
  ///
  /// In en, this message translates to:
  /// **'Visits and spending'**
  String get maintenanceTrend;

  /// No description provided for @maintenanceHistory.
  ///
  /// In en, this message translates to:
  /// **'Matching visits'**
  String get maintenanceHistory;

  /// No description provided for @visitService.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get visitService;

  /// No description provided for @visitRepair.
  ///
  /// In en, this message translates to:
  /// **'Repair'**
  String get visitRepair;

  /// No description provided for @visitUpgrade.
  ///
  /// In en, this message translates to:
  /// **'Upgrade'**
  String get visitUpgrade;

  /// No description provided for @visitKind.
  ///
  /// In en, this message translates to:
  /// **'Visit type'**
  String get visitKind;

  /// No description provided for @visitWork.
  ///
  /// In en, this message translates to:
  /// **'Work performed'**
  String get visitWork;

  /// No description provided for @visitTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get visitTotal;

  /// No description provided for @visitPriceHint.
  ///
  /// In en, this message translates to:
  /// **'Leave blank if unknown. Enter 0 for free work.'**
  String get visitPriceHint;

  /// No description provided for @visitReading.
  ///
  /// In en, this message translates to:
  /// **'Odometer (optional)'**
  String get visitReading;

  /// No description provided for @visitMore.
  ///
  /// In en, this message translates to:
  /// **'Workshop, tasks and more'**
  String get visitMore;

  /// No description provided for @visitHint.
  ///
  /// In en, this message translates to:
  /// **'Item amounts never change the total.'**
  String get visitHint;

  /// No description provided for @visitWorkshop.
  ///
  /// In en, this message translates to:
  /// **'Workshop'**
  String get visitWorkshop;

  /// No description provided for @visitTags.
  ///
  /// In en, this message translates to:
  /// **'Tags (comma separated)'**
  String get visitTags;

  /// No description provided for @visitTask.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get visitTask;

  /// No description provided for @visitAdd.
  ///
  /// In en, this message translates to:
  /// **'Add task'**
  String get visitAdd;

  /// No description provided for @visitAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get visitAmount;

  /// No description provided for @visitOil.
  ///
  /// In en, this message translates to:
  /// **'Oil change'**
  String get visitOil;

  /// No description provided for @visitChain.
  ///
  /// In en, this message translates to:
  /// **'Chain service'**
  String get visitChain;

  /// No description provided for @visitTires.
  ///
  /// In en, this message translates to:
  /// **'Tire replacement'**
  String get visitTires;

  /// No description provided for @visitRotate.
  ///
  /// In en, this message translates to:
  /// **'Tire rotation'**
  String get visitRotate;

  /// No description provided for @visitBrakes.
  ///
  /// In en, this message translates to:
  /// **'Brake service'**
  String get visitBrakes;

  /// No description provided for @visitBattery.
  ///
  /// In en, this message translates to:
  /// **'Battery check'**
  String get visitBattery;

  /// No description provided for @visitSave.
  ///
  /// In en, this message translates to:
  /// **'Save visit'**
  String get visitSave;

  /// No description provided for @visitMissing.
  ///
  /// In en, this message translates to:
  /// **'Describe the work performed.'**
  String get visitMissing;

  /// No description provided for @visitInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check each task and amount. Use up to 14 whole digits and 3 decimal places.'**
  String get visitInvalid;

  /// No description provided for @visitLength.
  ///
  /// In en, this message translates to:
  /// **'Limit descriptions and workshop to 200 characters, each tag to 100 and notes to 5000.'**
  String get visitLength;

  /// No description provided for @visitUnknown.
  ///
  /// In en, this message translates to:
  /// **'Total unknown'**
  String get visitUnknown;

  /// No description provided for @visitFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get visitFree;

  /// No description provided for @visitFailed.
  ///
  /// In en, this message translates to:
  /// **'Not saved. Your entries are still here. Free some space or remove a file and try again.'**
  String get visitFailed;

  /// No description provided for @visitDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get visitDate;

  /// No description provided for @visitTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get visitTime;

  /// No description provided for @visitBelow.
  ///
  /// In en, this message translates to:
  /// **'Lower than the {reading} of {moment}. Check the number and date.'**
  String visitBelow(String reading, String moment);

  /// No description provided for @logFuel.
  ///
  /// In en, this message translates to:
  /// **'Log fuel'**
  String get logFuel;

  /// No description provided for @saveFuel.
  ///
  /// In en, this message translates to:
  /// **'Save fuel'**
  String get saveFuel;

  /// No description provided for @fuelGrade.
  ///
  /// In en, this message translates to:
  /// **'Fuel grade'**
  String get fuelGrade;

  /// No description provided for @fuelTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get fuelTotal;

  /// No description provided for @fuelVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get fuelVolume;

  /// No description provided for @fuelPrice.
  ///
  /// In en, this message translates to:
  /// **'Price'**
  String get fuelPrice;

  /// No description provided for @fuelStation.
  ///
  /// In en, this message translates to:
  /// **'Station'**
  String get fuelStation;

  /// No description provided for @fuelLevel.
  ///
  /// In en, this message translates to:
  /// **'Tank after filling'**
  String get fuelLevel;

  /// No description provided for @fillUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get fillUnknown;

  /// No description provided for @fillFull.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get fillFull;

  /// No description provided for @fillPartial.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get fillPartial;

  /// No description provided for @fuelMissed.
  ///
  /// In en, this message translates to:
  /// **'Missed a previous fill-up'**
  String get fuelMissed;

  /// No description provided for @fuelCalculated.
  ///
  /// In en, this message translates to:
  /// **'Calculated'**
  String get fuelCalculated;

  /// No description provided for @previousPrice.
  ///
  /// In en, this message translates to:
  /// **'Use previous price'**
  String get previousPrice;

  /// No description provided for @fuelRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter a volume or total.'**
  String get fuelRequired;

  /// No description provided for @fuelInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the amounts. Use a positive volume, up to six decimal places for volume and price, and three for total.'**
  String get fuelInvalid;

  /// No description provided for @fuelTooLong.
  ///
  /// In en, this message translates to:
  /// **'Use up to 100 characters for grade and 200 for station.'**
  String get fuelTooLong;

  /// No description provided for @fuelReading.
  ///
  /// In en, this message translates to:
  /// **'Odometer (optional)'**
  String get fuelReading;

  /// No description provided for @fuelUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Choose a vehicle that takes fuel.'**
  String get fuelUnavailable;

  /// No description provided for @logCharging.
  ///
  /// In en, this message translates to:
  /// **'Log charging'**
  String get logCharging;

  /// No description provided for @saveCharging.
  ///
  /// In en, this message translates to:
  /// **'Save charging session'**
  String get saveCharging;

  /// No description provided for @chargeLocation.
  ///
  /// In en, this message translates to:
  /// **'Charging location'**
  String get chargeLocation;

  /// No description provided for @chargeHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get chargeHome;

  /// No description provided for @chargePublic.
  ///
  /// In en, this message translates to:
  /// **'Public'**
  String get chargePublic;

  /// No description provided for @chargeWork.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get chargeWork;

  /// No description provided for @chargeOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get chargeOther;

  /// No description provided for @chargeEnergy.
  ///
  /// In en, this message translates to:
  /// **'Energy delivered (kWh)'**
  String get chargeEnergy;

  /// No description provided for @chargeTariff.
  ///
  /// In en, this message translates to:
  /// **'Tariff per kWh'**
  String get chargeTariff;

  /// No description provided for @chargeReuse.
  ///
  /// In en, this message translates to:
  /// **'Reuse tariff'**
  String get chargeReuse;

  /// No description provided for @chargeTotal.
  ///
  /// In en, this message translates to:
  /// **'Total cost'**
  String get chargeTotal;

  /// No description provided for @chargeFree.
  ///
  /// In en, this message translates to:
  /// **'Enter 0 for a free session.'**
  String get chargeFree;

  /// No description provided for @chargeCalculated.
  ///
  /// In en, this message translates to:
  /// **'Calculated total'**
  String get chargeCalculated;

  /// No description provided for @chargePower.
  ///
  /// In en, this message translates to:
  /// **'Power (kW)'**
  String get chargePower;

  /// No description provided for @chargeMinutes.
  ///
  /// In en, this message translates to:
  /// **'Duration (min)'**
  String get chargeMinutes;

  /// No description provided for @chargeStart.
  ///
  /// In en, this message translates to:
  /// **'Battery start (%)'**
  String get chargeStart;

  /// No description provided for @chargeEnd.
  ///
  /// In en, this message translates to:
  /// **'Battery end (%)'**
  String get chargeEnd;

  /// No description provided for @chargeCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get chargeCurrent;

  /// No description provided for @chargeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get chargeUnknown;

  /// No description provided for @chargeOdometer.
  ///
  /// In en, this message translates to:
  /// **'Odometer (optional)'**
  String get chargeOdometer;

  /// No description provided for @chargeVehicle.
  ///
  /// In en, this message translates to:
  /// **'Choose a battery electric or plug-in hybrid vehicle.'**
  String get chargeVehicle;

  /// No description provided for @chargeNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Not saved. This device couldn’t store the charging session. Your entries are still here. Free some space, then try again.'**
  String get chargeNotSaved;

  /// No description provided for @chargeRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter energy or the total cost, including 0 for free.'**
  String get chargeRequired;

  /// No description provided for @chargeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the value for'**
  String get chargeInvalid;

  /// No description provided for @needsAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get needsAttention;

  /// No description provided for @needsAttentionHint.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing to review} =1{1 item to review} other{{count} items to review}}'**
  String needsAttentionHint(int count);

  /// No description provided for @needsAttentionEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing needs attention'**
  String get needsAttentionEmptyTitle;

  /// No description provided for @needsAttentionEmpty.
  ///
  /// In en, this message translates to:
  /// **'Rejected entries, stale edits and likely duplicates appear here when your decision is needed.'**
  String get needsAttentionEmpty;

  /// No description provided for @syncLabelAttention.
  ///
  /// In en, this message translates to:
  /// **'Sync: {count} need attention'**
  String syncLabelAttention(int count);

  /// No description provided for @notAcceptedSection.
  ///
  /// In en, this message translates to:
  /// **'Not accepted ({count})'**
  String notAcceptedSection(int count);

  /// No description provided for @staleEditsSection.
  ///
  /// In en, this message translates to:
  /// **'Saved edits ({count})'**
  String staleEditsSection(int count);

  /// No description provided for @likelyDuplicatesSection.
  ///
  /// In en, this message translates to:
  /// **'Likely duplicates ({count})'**
  String likelyDuplicatesSection(int count);

  /// No description provided for @likelyDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Likely duplicate'**
  String get likelyDuplicate;

  /// No description provided for @affectedFields.
  ///
  /// In en, this message translates to:
  /// **'Affected fields'**
  String get affectedFields;

  /// No description provided for @provisionalEffects.
  ///
  /// In en, this message translates to:
  /// **'Provisional effects'**
  String get provisionalEffects;

  /// No description provided for @attachedFiles.
  ///
  /// In en, this message translates to:
  /// **'Attached files'**
  String get attachedFiles;

  /// No description provided for @fieldVehicle.
  ///
  /// In en, this message translates to:
  /// **'Vehicle'**
  String get fieldVehicle;

  /// No description provided for @fieldCurrency.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get fieldCurrency;

  /// No description provided for @fieldAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get fieldAmount;

  /// No description provided for @fieldReading.
  ///
  /// In en, this message translates to:
  /// **'Odometer'**
  String get fieldReading;

  /// No description provided for @fieldDateTime.
  ///
  /// In en, this message translates to:
  /// **'Date and time'**
  String get fieldDateTime;

  /// No description provided for @fieldFuel.
  ///
  /// In en, this message translates to:
  /// **'Fuel details'**
  String get fieldFuel;

  /// No description provided for @fieldCharging.
  ///
  /// In en, this message translates to:
  /// **'Charging details'**
  String get fieldCharging;

  /// No description provided for @fieldMaintenance.
  ///
  /// In en, this message translates to:
  /// **'Maintenance details'**
  String get fieldMaintenance;

  /// No description provided for @fieldExpense.
  ///
  /// In en, this message translates to:
  /// **'Expense details'**
  String get fieldExpense;

  /// No description provided for @fieldNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get fieldNotes;

  /// No description provided for @fieldRelatedRecord.
  ///
  /// In en, this message translates to:
  /// **'Related record'**
  String get fieldRelatedRecord;

  /// No description provided for @fieldSubmissionId.
  ///
  /// In en, this message translates to:
  /// **'Submission ID'**
  String get fieldSubmissionId;

  /// No description provided for @fieldAccess.
  ///
  /// In en, this message translates to:
  /// **'Garage access'**
  String get fieldAccess;

  /// No description provided for @fieldSession.
  ///
  /// In en, this message translates to:
  /// **'Session'**
  String get fieldSession;

  /// No description provided for @fieldFileSize.
  ///
  /// In en, this message translates to:
  /// **'File size'**
  String get fieldFileSize;

  /// No description provided for @fieldFileType.
  ///
  /// In en, this message translates to:
  /// **'File type'**
  String get fieldFileType;

  /// No description provided for @fieldStoredFile.
  ///
  /// In en, this message translates to:
  /// **'Stored file'**
  String get fieldStoredFile;

  /// No description provided for @fieldFileId.
  ///
  /// In en, this message translates to:
  /// **'File ID'**
  String get fieldFileId;

  /// No description provided for @fieldRecordDetails.
  ///
  /// In en, this message translates to:
  /// **'Record details'**
  String get fieldRecordDetails;

  /// No description provided for @effectHistory.
  ///
  /// In en, this message translates to:
  /// **'Local history'**
  String get effectHistory;

  /// No description provided for @effectSpending.
  ///
  /// In en, this message translates to:
  /// **'Spending totals'**
  String get effectSpending;

  /// No description provided for @effectFuelEfficiency.
  ///
  /// In en, this message translates to:
  /// **'Fuel efficiency'**
  String get effectFuelEfficiency;

  /// No description provided for @effectChargingEfficiency.
  ///
  /// In en, this message translates to:
  /// **'Charging efficiency'**
  String get effectChargingEfficiency;

  /// No description provided for @effectDistance.
  ///
  /// In en, this message translates to:
  /// **'Odometer and distance'**
  String get effectDistance;

  /// No description provided for @effectWaitingFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 attached file waiting} other{{count} attached files waiting}}'**
  String effectWaitingFiles(int count);

  /// No description provided for @effectLocalFileOnly.
  ///
  /// In en, this message translates to:
  /// **'Stored only on this device; not on other devices'**
  String get effectLocalFileOnly;

  /// No description provided for @effectSeparateEdit.
  ///
  /// In en, this message translates to:
  /// **'Saved separately on this device; excluded from History and totals'**
  String get effectSeparateEdit;

  /// No description provided for @refusedPowertrain.
  ///
  /// In en, this message translates to:
  /// **'This vehicle doesn’t support this energy type. Move this entry to a compatible active vehicle or discard it.'**
  String get refusedPowertrain;

  /// No description provided for @refusedNotFound.
  ///
  /// In en, this message translates to:
  /// **'This vehicle is no longer available on the server. Move this entry to an active vehicle, export or discard it.'**
  String get refusedNotFound;

  /// No description provided for @refusedRelated.
  ///
  /// In en, this message translates to:
  /// **'The linked record is no longer available. Correct the link or discard this entry.'**
  String get refusedRelated;

  /// No description provided for @refusedSession.
  ///
  /// In en, this message translates to:
  /// **'Your session expired before this entry could sync. Sign in again to keep and upload it.'**
  String get refusedSession;

  /// No description provided for @refusedFields.
  ///
  /// In en, this message translates to:
  /// **'Some fields weren’t accepted by the server. Review and correct them, or export before discarding.'**
  String get refusedFields;

  /// No description provided for @refusedConflictHelp.
  ///
  /// In en, this message translates to:
  /// **'The server already has a different record under this submission ID. Correct saves it under a new ID and keeps its files.'**
  String get refusedConflictHelp;

  /// No description provided for @refusedFileConflict.
  ///
  /// In en, this message translates to:
  /// **'The server already has a different file under this ID. Retry saves it under a new ID.'**
  String get refusedFileConflict;

  /// No description provided for @correctEntry.
  ///
  /// In en, this message translates to:
  /// **'Correct'**
  String get correctEntry;

  /// No description provided for @retryEntry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryEntry;

  /// No description provided for @signInAgain.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get signInAgain;

  /// No description provided for @signInPermissionHelp.
  ///
  /// In en, this message translates to:
  /// **'This session is still active without write access. Export your work or sign in with an authorized account from Settings.'**
  String get signInPermissionHelp;

  /// No description provided for @moveToVehicle.
  ///
  /// In en, this message translates to:
  /// **'Move to another vehicle'**
  String get moveToVehicle;

  /// No description provided for @chooseNewVehicle.
  ///
  /// In en, this message translates to:
  /// **'Choose an active vehicle'**
  String get chooseNewVehicle;

  /// No description provided for @openVehicle.
  ///
  /// In en, this message translates to:
  /// **'Open vehicle'**
  String get openVehicle;

  /// No description provided for @openEntry.
  ///
  /// In en, this message translates to:
  /// **'Open entry'**
  String get openEntry;

  /// No description provided for @openFileLabel.
  ///
  /// In en, this message translates to:
  /// **'Open file'**
  String get openFileLabel;

  /// No description provided for @exportEntry.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get exportEntry;

  /// No description provided for @discardEntry.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discardEntry;

  /// No description provided for @discardEntryAsk.
  ///
  /// In en, this message translates to:
  /// **'Permanently discard this entry from this device? This can’t be undone.'**
  String get discardEntryAsk;

  /// No description provided for @discardEntryFilesAsk.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Permanently discard this entry and its 1 attached file from this device? This can’t be undone.} other{Permanently discard this entry and its {count} attached files from this device? This can’t be undone.}}'**
  String discardEntryFilesAsk(int count);

  /// No description provided for @discardFileAsk.
  ///
  /// In en, this message translates to:
  /// **'Permanently discard “{name}” from this device? This can’t be undone.'**
  String discardFileAsk(String name);

  /// No description provided for @confirmDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard permanently'**
  String get confirmDiscard;

  /// No description provided for @duplicateReason.
  ///
  /// In en, this message translates to:
  /// **'Entered separately with different submission IDs (not a retry). Nothing is merged or deleted automatically.'**
  String get duplicateReason;

  /// No description provided for @duplicateSameTime.
  ///
  /// In en, this message translates to:
  /// **'Same minute'**
  String get duplicateSameTime;

  /// No description provided for @duplicateMinutesApart.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 min apart} other{{count} min apart}}'**
  String duplicateMinutesApart(int count);

  /// No description provided for @duplicateHoursApart.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hr apart} other{{count} hr apart}}'**
  String duplicateHoursApart(int count);

  /// No description provided for @keepBoth.
  ///
  /// In en, this message translates to:
  /// **'Keep both'**
  String get keepBoth;

  /// No description provided for @removeThisEntry.
  ///
  /// In en, this message translates to:
  /// **'Remove this entry'**
  String get removeThisEntry;

  /// No description provided for @removeDuplicateAsk.
  ///
  /// In en, this message translates to:
  /// **'Remove this entry from History? The other entry and its files stay untouched.'**
  String get removeDuplicateAsk;

  /// No description provided for @removeDuplicateFilesAsk.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove this entry and its 1 attached file? Open it first if you want to save a copy. The other entry stays untouched.} other{Remove this entry and its {count} attached files? Open it first if you want to save a copy. The other entry stays untouched.}}'**
  String removeDuplicateFilesAsk(int count);

  /// No description provided for @synced.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get synced;

  /// No description provided for @noFiles.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get noFiles;

  /// No description provided for @compareVehicle.
  ///
  /// In en, this message translates to:
  /// **'Vehicle'**
  String get compareVehicle;

  /// No description provided for @compareType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get compareType;

  /// No description provided for @compareTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get compareTime;

  /// No description provided for @compareCost.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get compareCost;

  /// No description provided for @compareReading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get compareReading;

  /// No description provided for @compareFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get compareFiles;

  /// No description provided for @openNeedsAttention.
  ///
  /// In en, this message translates to:
  /// **'Open Needs attention'**
  String get openNeedsAttention;

  /// No description provided for @currencyUpdatedNotice.
  ///
  /// In en, this message translates to:
  /// **'This entry was saved in {oldCurrency}. Saving updates it to {newCurrency} — check the amount first.'**
  String currencyUpdatedNotice(String oldCurrency, String newCurrency);

  /// No description provided for @reassignedNotice.
  ///
  /// In en, this message translates to:
  /// **'Moved to {vehicle} and queued to sync.'**
  String reassignedNotice(String vehicle);

  /// No description provided for @staleEditChanged.
  ///
  /// In en, this message translates to:
  /// **'The server record changed on another device. Review your edit against the latest version, export or discard it.'**
  String get staleEditChanged;

  /// No description provided for @staleEditGone.
  ///
  /// In en, this message translates to:
  /// **'The original record was deleted. Review, export or discard your saved edit.'**
  String get staleEditGone;

  /// No description provided for @unknownVehicle.
  ///
  /// In en, this message translates to:
  /// **'Unavailable vehicle'**
  String get unknownVehicle;

  /// No description provided for @garageName.
  ///
  /// In en, this message translates to:
  /// **'Garage name'**
  String get garageName;

  /// No description provided for @garageNameMissing.
  ///
  /// In en, this message translates to:
  /// **'Enter a garage name.'**
  String get garageNameMissing;

  /// No description provided for @garageNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Use up to 80 characters.'**
  String get garageNameTooLong;

  /// No description provided for @currencyInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a three-letter ISO 4217 code such as IDR or USD.'**
  String get currencyInvalid;

  /// No description provided for @currencyHint.
  ///
  /// In en, this message translates to:
  /// **'Three-letter ISO 4217 code. Locks once you save the first record with an amount.'**
  String get currencyHint;

  /// No description provided for @currencyLocked.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get currencyLocked;

  /// No description provided for @currencyLockedHelp.
  ///
  /// In en, this message translates to:
  /// **'Currency is locked to {code} because this garage has recorded amounts. Recorded amounts keep their original currency and are never converted or relabeled.'**
  String currencyLockedHelp(String code);

  /// No description provided for @garageOwnerOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the garage owner can change the name or currency.'**
  String get garageOwnerOnly;

  /// No description provided for @garageSaved.
  ///
  /// In en, this message translates to:
  /// **'Garage settings saved.'**
  String get garageSaved;

  /// No description provided for @garageSaveOffline.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix, so garage settings weren’t changed. Check your connection and try again.'**
  String get garageSaveOffline;

  /// No description provided for @garageSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'Name and currency'**
  String get garageSettingsHint;

  /// No description provided for @documentsSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'Vehicle profiles, registration and insurance'**
  String get documentsSettingsHint;

  /// No description provided for @syncStorageHint.
  ///
  /// In en, this message translates to:
  /// **'Offline copies and safe clearing'**
  String get syncStorageHint;

  /// No description provided for @cachedFilesSummary.
  ///
  /// In en, this message translates to:
  /// **'Cached files: {size}'**
  String cachedFilesSummary(String size);

  /// No description provided for @recordedSpending.
  ///
  /// In en, this message translates to:
  /// **'Recorded spending'**
  String get recordedSpending;

  /// No description provided for @historySearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search history'**
  String get historySearchLabel;

  /// No description provided for @historySearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search description, workshop, station, tags'**
  String get historySearchHint;

  /// No description provided for @filters.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get filters;

  /// No description provided for @clearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get clearFilters;

  /// No description provided for @clearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get clearSearch;

  /// No description provided for @recordTypeFilter.
  ///
  /// In en, this message translates to:
  /// **'Record type'**
  String get recordTypeFilter;

  /// No description provided for @maintenanceCategoryFilter.
  ///
  /// In en, this message translates to:
  /// **'Maintenance category'**
  String get maintenanceCategoryFilter;

  /// No description provided for @expenseCategoryFilter.
  ///
  /// In en, this message translates to:
  /// **'Expense category'**
  String get expenseCategoryFilter;

  /// No description provided for @tagsFilter.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get tagsFilter;

  /// No description provided for @fuelGradeFilter.
  ///
  /// In en, this message translates to:
  /// **'Fuel grade'**
  String get fuelGradeFilter;

  /// No description provided for @dateRangeFilter.
  ///
  /// In en, this message translates to:
  /// **'Date range'**
  String get dateRangeFilter;

  /// No description provided for @dateRangeAll.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get dateRangeAll;

  /// No description provided for @dateRangeThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get dateRangeThisMonth;

  /// No description provided for @dateRangeLastMonth.
  ///
  /// In en, this message translates to:
  /// **'Last month'**
  String get dateRangeLastMonth;

  /// No description provided for @dateRangeLast3Months.
  ///
  /// In en, this message translates to:
  /// **'Last 3 months'**
  String get dateRangeLast3Months;

  /// No description provided for @dateRangeLast6Months.
  ///
  /// In en, this message translates to:
  /// **'Last 6 months'**
  String get dateRangeLast6Months;

  /// No description provided for @dateRangeLast12Months.
  ///
  /// In en, this message translates to:
  /// **'Last 12 months'**
  String get dateRangeLast12Months;

  /// No description provided for @dateRangeThisYear.
  ///
  /// In en, this message translates to:
  /// **'This year'**
  String get dateRangeThisYear;

  /// No description provided for @dateRangeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get dateRangeCustom;

  /// No description provided for @startDate.
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get startDate;

  /// No description provided for @endDate.
  ///
  /// In en, this message translates to:
  /// **'End date'**
  String get endDate;

  /// No description provided for @historyNoMatchesTitle.
  ///
  /// In en, this message translates to:
  /// **'No matching records'**
  String get historyNoMatchesTitle;

  /// No description provided for @historyNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No records match your current search or filters.'**
  String get historyNoMatches;

  /// No description provided for @historyTableDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get historyTableDate;

  /// No description provided for @historyTableVehicle.
  ///
  /// In en, this message translates to:
  /// **'Vehicle'**
  String get historyTableVehicle;

  /// No description provided for @historyTableSummary.
  ///
  /// In en, this message translates to:
  /// **'Type / Summary'**
  String get historyTableSummary;

  /// No description provided for @historyTableMeasure.
  ///
  /// In en, this message translates to:
  /// **'Odometer / Qty'**
  String get historyTableMeasure;

  /// No description provided for @historyTableStatus.
  ///
  /// In en, this message translates to:
  /// **'Status / Files'**
  String get historyTableStatus;

  /// No description provided for @historyTableAmount.
  ///
  /// In en, this message translates to:
  /// **'Recorded amount'**
  String get historyTableAmount;

  /// No description provided for @historyFilterCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 active filter} other{{count} active filters}}'**
  String historyFilterCount(int count);

  /// No description provided for @historyMatchingCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 matching record} other{{count} matching records}}'**
  String historyMatchingCount(int count);

  /// No description provided for @historyCustomRange.
  ///
  /// In en, this message translates to:
  /// **'{start} – {end}'**
  String historyCustomRange(String start, String end);

  /// No description provided for @historyFromDate.
  ///
  /// In en, this message translates to:
  /// **'From {date}'**
  String historyFromDate(String date);

  /// No description provided for @historyUntilDate.
  ///
  /// In en, this message translates to:
  /// **'Until {date}'**
  String historyUntilDate(String date);

  /// No description provided for @statsTabCosts.
  ///
  /// In en, this message translates to:
  /// **'Costs'**
  String get statsTabCosts;

  /// No description provided for @statsTabEnergy.
  ///
  /// In en, this message translates to:
  /// **'Energy'**
  String get statsTabEnergy;

  /// No description provided for @statsTabDistance.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get statsTabDistance;

  /// No description provided for @statsTabMaintenance.
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get statsTabMaintenance;

  /// No description provided for @statsPeriod.
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get statsPeriod;

  /// No description provided for @statsPeriodThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get statsPeriodThisMonth;

  /// No description provided for @statsPeriodLastMonth.
  ///
  /// In en, this message translates to:
  /// **'Last month'**
  String get statsPeriodLastMonth;

  /// No description provided for @statsPeriodLast3Months.
  ///
  /// In en, this message translates to:
  /// **'Last 3 months'**
  String get statsPeriodLast3Months;

  /// No description provided for @statsPeriodLast6Months.
  ///
  /// In en, this message translates to:
  /// **'Last 6 months'**
  String get statsPeriodLast6Months;

  /// No description provided for @statsPeriodLast12Months.
  ///
  /// In en, this message translates to:
  /// **'Last 12 months'**
  String get statsPeriodLast12Months;

  /// No description provided for @statsPeriodThisYear.
  ///
  /// In en, this message translates to:
  /// **'This year'**
  String get statsPeriodThisYear;

  /// No description provided for @statsPeriodAllTime.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get statsPeriodAllTime;

  /// No description provided for @statsPeriodCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom dates'**
  String get statsPeriodCustom;

  /// No description provided for @statsStartDate.
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get statsStartDate;

  /// No description provided for @statsEndDate.
  ///
  /// In en, this message translates to:
  /// **'End date'**
  String get statsEndDate;

  /// No description provided for @statsApplyDates.
  ///
  /// In en, this message translates to:
  /// **'Apply dates'**
  String get statsApplyDates;

  /// No description provided for @statsDateOrderError.
  ///
  /// In en, this message translates to:
  /// **'End date must be on or after the start date.'**
  String get statsDateOrderError;

  /// No description provided for @statsActiveOnly.
  ///
  /// In en, this message translates to:
  /// **'Active only'**
  String get statsActiveOnly;

  /// No description provided for @statsDistanceCovered.
  ///
  /// In en, this message translates to:
  /// **'Distance covered'**
  String get statsDistanceCovered;

  /// No description provided for @statsCoveredRange.
  ///
  /// In en, this message translates to:
  /// **'Covered {start} – {end}'**
  String statsCoveredRange(String start, String end);

  /// No description provided for @statsCoveredSingle.
  ///
  /// In en, this message translates to:
  /// **'Covered {date}'**
  String statsCoveredSingle(String date);

  /// No description provided for @statsEstimatedBoundary.
  ///
  /// In en, this message translates to:
  /// **'Estimated boundary'**
  String get statsEstimatedBoundary;

  /// No description provided for @statsMinimumGap.
  ///
  /// In en, this message translates to:
  /// **'At least · meter gap in period'**
  String get statsMinimumGap;

  /// No description provided for @statsPartialHistory.
  ///
  /// In en, this message translates to:
  /// **'Partial offline history'**
  String get statsPartialHistory;

  /// No description provided for @statsIncompleteHistory.
  ///
  /// In en, this message translates to:
  /// **'Offline history on this device is incomplete. Totals may omit unloaded records until synced.'**
  String get statsIncompleteHistory;

  /// No description provided for @statsDailyUsage.
  ///
  /// In en, this message translates to:
  /// **'Daily usage'**
  String get statsDailyUsage;

  /// No description provided for @statsWeeklyUsage.
  ///
  /// In en, this message translates to:
  /// **'Weekly usage'**
  String get statsWeeklyUsage;

  /// No description provided for @statsMonthlyUsage.
  ///
  /// In en, this message translates to:
  /// **'Monthly usage'**
  String get statsMonthlyUsage;

  /// No description provided for @statsYearlyUsage.
  ///
  /// In en, this message translates to:
  /// **'Yearly usage'**
  String get statsYearlyUsage;

  /// No description provided for @statsTapToInspect.
  ///
  /// In en, this message translates to:
  /// **'Tap a bar to inspect'**
  String get statsTapToInspect;

  /// No description provided for @statsNoCoverage.
  ///
  /// In en, this message translates to:
  /// **'No coverage'**
  String get statsNoCoverage;

  /// No description provided for @statsByVehicle.
  ///
  /// In en, this message translates to:
  /// **'By vehicle'**
  String get statsByVehicle;

  /// No description provided for @statsMeterHistory.
  ///
  /// In en, this message translates to:
  /// **'Meter history'**
  String get statsMeterHistory;

  /// No description provided for @statsBoundaryReading.
  ///
  /// In en, this message translates to:
  /// **'Boundary reading'**
  String get statsBoundaryReading;

  /// No description provided for @statsNeedMoreReadingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Need another reading'**
  String get statsNeedMoreReadingsTitle;

  /// No description provided for @statsNeedMoreReadings.
  ///
  /// In en, this message translates to:
  /// **'One reading shows the odometer, not how far you travelled. Add another reading to see distance and trends here.'**
  String get statsNeedMoreReadings;

  /// No description provided for @statsDiscontinuityOnlyTitle.
  ///
  /// In en, this message translates to:
  /// **'Distance unknown in this period'**
  String get statsDiscontinuityOnlyTitle;

  /// No description provided for @statsDiscontinuityOnly.
  ///
  /// In en, this message translates to:
  /// **'An unresolved odometer drop or replacement covers this range, so no distance is guessed.'**
  String get statsDiscontinuityOnly;

  /// No description provided for @costEnergy.
  ///
  /// In en, this message translates to:
  /// **'Energy'**
  String get costEnergy;

  /// No description provided for @costRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get costRunning;

  /// No description provided for @costTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get costTotal;

  /// No description provided for @costIncludes.
  ///
  /// In en, this message translates to:
  /// **'Energy includes fuel and charging. Running adds maintenance. Total adds standalone expenses.'**
  String get costIncludes;

  /// No description provided for @costEmpty.
  ///
  /// In en, this message translates to:
  /// **'No recorded amounts in this period.'**
  String get costEmpty;

  /// No description provided for @costCoverage.
  ///
  /// In en, this message translates to:
  /// **'Rates need continuous distance coverage for the same period.'**
  String get costCoverage;

  /// No description provided for @costArchived.
  ///
  /// In en, this message translates to:
  /// **'Archived history unverified'**
  String get costArchived;

  /// No description provided for @costCurrency.
  ///
  /// In en, this message translates to:
  /// **'Amounts in other currencies are excluded.'**
  String get costCurrency;

  /// No description provided for @costCategories.
  ///
  /// In en, this message translates to:
  /// **'By category'**
  String get costCategories;

  /// No description provided for @costTrend.
  ///
  /// In en, this message translates to:
  /// **'Spending trend'**
  String get costTrend;

  /// No description provided for @costPending.
  ///
  /// In en, this message translates to:
  /// **'Includes pending payments'**
  String get costPending;

  /// No description provided for @statsChargingCosts.
  ///
  /// In en, this message translates to:
  /// **'Recorded energy costs'**
  String get statsChargingCosts;

  /// No description provided for @statsChargingEmpty.
  ///
  /// In en, this message translates to:
  /// **'No fuel or charging records in this period'**
  String get statsChargingEmpty;

  /// No description provided for @statsChargingMixed.
  ///
  /// In en, this message translates to:
  /// **'Distance can’t be split by energy source.'**
  String get statsChargingMixed;

  /// No description provided for @statsChargingPartial.
  ///
  /// In en, this message translates to:
  /// **'Partial coverage'**
  String get statsChargingPartial;

  /// No description provided for @statsChargingShow.
  ///
  /// In en, this message translates to:
  /// **'View energy records'**
  String get statsChargingShow;

  /// No description provided for @statsChargingHide.
  ///
  /// In en, this message translates to:
  /// **'Hide energy records'**
  String get statsChargingHide;

  /// No description provided for @statsChargingUnmatched.
  ///
  /// In en, this message translates to:
  /// **'No matching distance'**
  String get statsChargingUnmatched;

  /// No description provided for @statsChargingMissing.
  ///
  /// In en, this message translates to:
  /// **'Some inputs or prices are missing.'**
  String get statsChargingMissing;

  /// No description provided for @statsFuelEconomy.
  ///
  /// In en, this message translates to:
  /// **'Fuel economy'**
  String get statsFuelEconomy;

  /// No description provided for @statsFuelPeriod.
  ///
  /// In en, this message translates to:
  /// **'Intervals ending with a full tank in this period'**
  String get statsFuelPeriod;

  /// No description provided for @statsFuelSparse.
  ///
  /// In en, this message translates to:
  /// **'Economy needs two full tanks with odometer readings and a volume for every fill after the first.'**
  String get statsFuelSparse;

  /// No description provided for @statsFuelPrice.
  ///
  /// In en, this message translates to:
  /// **'Average unit price'**
  String get statsFuelPrice;

  /// No description provided for @statsFuelMixed.
  ///
  /// In en, this message translates to:
  /// **'Mixed grades'**
  String get statsFuelMixed;

  /// No description provided for @statsFuelUnnamed.
  ///
  /// In en, this message translates to:
  /// **'Unspecified grade'**
  String get statsFuelUnnamed;

  /// No description provided for @statsFuelOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening tank · volume excluded'**
  String get statsFuelOpening;

  /// No description provided for @statsFuelClosing.
  ///
  /// In en, this message translates to:
  /// **'Closing tank'**
  String get statsFuelClosing;

  /// No description provided for @statsFuelAll.
  ///
  /// In en, this message translates to:
  /// **'All grades'**
  String get statsFuelAll;

  /// No description provided for @statsFuelHybrid.
  ///
  /// In en, this message translates to:
  /// **'A plug-in hybrid can also run on electricity, so distance per fuel unit is unavailable.'**
  String get statsFuelHybrid;

  /// No description provided for @careAdd.
  ///
  /// In en, this message translates to:
  /// **'Add reminder'**
  String get careAdd;

  /// No description provided for @careUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get careUpcoming;

  /// No description provided for @carePlanned.
  ///
  /// In en, this message translates to:
  /// **'Planned'**
  String get carePlanned;

  /// No description provided for @careGroup.
  ///
  /// In en, this message translates to:
  /// **'{name} · {count}'**
  String careGroup(String name, int count);

  /// No description provided for @careOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get careOverdue;

  /// No description provided for @careDue.
  ///
  /// In en, this message translates to:
  /// **'Due'**
  String get careDue;

  /// No description provided for @careDueSoon.
  ///
  /// In en, this message translates to:
  /// **'Due soon'**
  String get careDueSoon;

  /// No description provided for @careOnTrack.
  ///
  /// In en, this message translates to:
  /// **'On track'**
  String get careOnTrack;

  /// No description provided for @careNoDue.
  ///
  /// In en, this message translates to:
  /// **'No due date'**
  String get careNoDue;

  /// No description provided for @careToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get careToday;

  /// No description provided for @careDaysLeft.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day left} other{{count} days left}}'**
  String careDaysLeft(int count);

  /// No description provided for @careDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day ago} other{{count} days ago}}'**
  String careDaysAgo(int count);

  /// No description provided for @careDistanceLeft.
  ///
  /// In en, this message translates to:
  /// **'{distance} left'**
  String careDistanceLeft(String distance);

  /// No description provided for @careDistancePast.
  ///
  /// In en, this message translates to:
  /// **'{distance} past'**
  String careDistancePast(String distance);

  /// No description provided for @careDistanceReached.
  ///
  /// In en, this message translates to:
  /// **'Distance reached'**
  String get careDistanceReached;

  /// No description provided for @careNeedsReading.
  ///
  /// In en, this message translates to:
  /// **'Add an odometer reading to see the distance left'**
  String get careNeedsReading;

  /// No description provided for @careEither.
  ///
  /// In en, this message translates to:
  /// **'{first} or {second}'**
  String careEither(String first, String second);

  /// No description provided for @careSnoozed.
  ///
  /// In en, this message translates to:
  /// **'Snoozed until {date}'**
  String careSnoozed(String date);

  /// No description provided for @careLastReading.
  ///
  /// In en, this message translates to:
  /// **'Last reading'**
  String get careLastReading;

  /// No description provided for @careFinish.
  ///
  /// In en, this message translates to:
  /// **'Mark done'**
  String get careFinish;

  /// No description provided for @careFinishAsk.
  ///
  /// In en, this message translates to:
  /// **'Mark this done? Nothing is added to History or spending.'**
  String get careFinishAsk;

  /// No description provided for @careFinished.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get careFinished;

  /// No description provided for @careSnooze.
  ///
  /// In en, this message translates to:
  /// **'Snooze'**
  String get careSnooze;

  /// No description provided for @careSnoozeHint.
  ///
  /// In en, this message translates to:
  /// **'Pauses its alerts. What makes it due stays the same.'**
  String get careSnoozeHint;

  /// No description provided for @careSnoozeUntil.
  ///
  /// In en, this message translates to:
  /// **'Snooze until'**
  String get careSnoozeUntil;

  /// No description provided for @careTomorrow.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow'**
  String get careTomorrow;

  /// No description provided for @careNextWeek.
  ///
  /// In en, this message translates to:
  /// **'In a week'**
  String get careNextWeek;

  /// No description provided for @careChooseDate.
  ///
  /// In en, this message translates to:
  /// **'Choose a date'**
  String get careChooseDate;

  /// No description provided for @careWake.
  ///
  /// In en, this message translates to:
  /// **'End snooze'**
  String get careWake;

  /// No description provided for @careReschedule.
  ///
  /// In en, this message translates to:
  /// **'Reschedule'**
  String get careReschedule;

  /// No description provided for @careSchedule.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get careSchedule;

  /// No description provided for @careRescheduleHint.
  ///
  /// In en, this message translates to:
  /// **'Change the date or distance'**
  String get careRescheduleHint;

  /// No description provided for @careEditHint.
  ///
  /// In en, this message translates to:
  /// **'Title, notes and when it is due'**
  String get careEditHint;

  /// No description provided for @careDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete reminder'**
  String get careDelete;

  /// No description provided for @careDeleteAsk.
  ///
  /// In en, this message translates to:
  /// **'Delete this reminder for good?'**
  String get careDeleteAsk;

  /// No description provided for @careReminder.
  ///
  /// In en, this message translates to:
  /// **'Reminder'**
  String get careReminder;

  /// No description provided for @careEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit reminder'**
  String get careEdit;

  /// No description provided for @careTitle.
  ///
  /// In en, this message translates to:
  /// **'What needs doing?'**
  String get careTitle;

  /// No description provided for @careTitleMissing.
  ///
  /// In en, this message translates to:
  /// **'Say what needs doing.'**
  String get careTitleMissing;

  /// No description provided for @careTitleLong.
  ///
  /// In en, this message translates to:
  /// **'Use up to 200 characters.'**
  String get careTitleLong;

  /// No description provided for @careDueDate.
  ///
  /// In en, this message translates to:
  /// **'Due date (optional)'**
  String get careDueDate;

  /// No description provided for @careDueOdometer.
  ///
  /// In en, this message translates to:
  /// **'Due at odometer (optional) ({unit})'**
  String careDueOdometer(String unit);

  /// No description provided for @careDueHint.
  ///
  /// In en, this message translates to:
  /// **'Leave both empty to keep it under Planned. With both, whichever comes first counts.'**
  String get careDueHint;

  /// No description provided for @careSave.
  ///
  /// In en, this message translates to:
  /// **'Save reminder'**
  String get careSave;

  /// No description provided for @careSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved in Care'**
  String get careSaved;

  /// No description provided for @careFromNote.
  ///
  /// In en, this message translates to:
  /// **'Create reminder'**
  String get careFromNote;

  /// No description provided for @careGone.
  ///
  /// In en, this message translates to:
  /// **'This reminder is gone. It was done or deleted.'**
  String get careGone;

  /// No description provided for @careChanged.
  ///
  /// In en, this message translates to:
  /// **'This reminder changed on another device. Look at it again before you change it.'**
  String get careChanged;

  /// No description provided for @careRefused.
  ///
  /// In en, this message translates to:
  /// **'You can’t change this reminder.'**
  String get careRefused;

  /// No description provided for @careUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix. Changing reminders needs a connection. Try again.'**
  String get careUnconfirmed;

  /// No description provided for @careOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening your reminders…'**
  String get careOpening;

  /// No description provided for @careNotHere.
  ///
  /// In en, this message translates to:
  /// **'Your reminders aren’t on this device yet. They load once you’re connected.'**
  String get careNotHere;

  /// No description provided for @careHowOften.
  ///
  /// In en, this message translates to:
  /// **'How often?'**
  String get careHowOften;

  /// No description provided for @careOnce.
  ///
  /// In en, this message translates to:
  /// **'Once'**
  String get careOnce;

  /// No description provided for @careRepeats.
  ///
  /// In en, this message translates to:
  /// **'Repeats'**
  String get careRepeats;

  /// No description provided for @careByTime.
  ///
  /// In en, this message translates to:
  /// **'Repeat by time (optional)'**
  String get careByTime;

  /// No description provided for @careByDistance.
  ///
  /// In en, this message translates to:
  /// **'Repeat by distance (optional) ({unit})'**
  String careByDistance(String unit);

  /// No description provided for @carePeriod.
  ///
  /// In en, this message translates to:
  /// **'Unit of time'**
  String get carePeriod;

  /// No description provided for @careUnitDays.
  ///
  /// In en, this message translates to:
  /// **'days'**
  String get careUnitDays;

  /// No description provided for @careUnitWeeks.
  ///
  /// In en, this message translates to:
  /// **'weeks'**
  String get careUnitWeeks;

  /// No description provided for @careUnitMonths.
  ///
  /// In en, this message translates to:
  /// **'months'**
  String get careUnitMonths;

  /// No description provided for @careUnitYears.
  ///
  /// In en, this message translates to:
  /// **'years'**
  String get careUnitYears;

  /// No description provided for @careRepeatHint.
  ///
  /// In en, this message translates to:
  /// **'With both, whichever comes first counts.'**
  String get careRepeatHint;

  /// No description provided for @careRepeatMissing.
  ///
  /// In en, this message translates to:
  /// **'Say how often it repeats, by time or by distance.'**
  String get careRepeatMissing;

  /// No description provided for @careWholeNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number from {least} to 999.'**
  String careWholeNumber(int least);

  /// No description provided for @careNextWhen.
  ///
  /// In en, this message translates to:
  /// **'When is it next due?'**
  String get careNextWhen;

  /// No description provided for @careFromLast.
  ///
  /// In en, this message translates to:
  /// **'From last time'**
  String get careFromLast;

  /// No description provided for @careKnown.
  ///
  /// In en, this message translates to:
  /// **'I know when'**
  String get careKnown;

  /// No description provided for @careLastDone.
  ///
  /// In en, this message translates to:
  /// **'Last done'**
  String get careLastDone;

  /// No description provided for @careLastMissing.
  ///
  /// In en, this message translates to:
  /// **'Say when it was last done.'**
  String get careLastMissing;

  /// No description provided for @careLastOdometer.
  ///
  /// In en, this message translates to:
  /// **'Odometer then (optional) ({unit})'**
  String careLastOdometer(String unit);

  /// No description provided for @careFromVisit.
  ///
  /// In en, this message translates to:
  /// **'From your visit on {date}'**
  String careFromVisit(String date);

  /// No description provided for @careNext.
  ///
  /// In en, this message translates to:
  /// **'Next due'**
  String get careNext;

  /// No description provided for @careNextDate.
  ///
  /// In en, this message translates to:
  /// **'Next due date (optional)'**
  String get careNextDate;

  /// No description provided for @careNextOdometer.
  ///
  /// In en, this message translates to:
  /// **'Next due at odometer (optional) ({unit})'**
  String careNextOdometer(String unit);

  /// No description provided for @careNextMissing.
  ///
  /// In en, this message translates to:
  /// **'Add the next date or odometer reading.'**
  String get careNextMissing;

  /// No description provided for @careAwaits.
  ///
  /// In en, this message translates to:
  /// **'The distance counts once you add the odometer reading from last time.'**
  String get careAwaits;

  /// No description provided for @careMoreAttention.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more needs attention} other{{count} more need attention}}'**
  String careMoreAttention(int count);

  /// No description provided for @careAttention.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 needs attention} other{{count} need attention}}'**
  String careAttention(int count);

  /// No description provided for @careOpens.
  ///
  /// In en, this message translates to:
  /// **'Opens Care'**
  String get careOpens;

  /// No description provided for @careAwaitsTag.
  ///
  /// In en, this message translates to:
  /// **'Needs last reading'**
  String get careAwaitsTag;

  /// No description provided for @careMore.
  ///
  /// In en, this message translates to:
  /// **'More settings'**
  String get careMore;

  /// No description provided for @careMoreHint.
  ///
  /// In en, this message translates to:
  /// **'Counting and warnings'**
  String get careMoreHint;

  /// No description provided for @careWarnMoreHint.
  ///
  /// In en, this message translates to:
  /// **'When to warn you'**
  String get careWarnMoreHint;

  /// No description provided for @careBasis.
  ///
  /// In en, this message translates to:
  /// **'Count the next one from'**
  String get careBasis;

  /// No description provided for @careBasisDone.
  ///
  /// In en, this message translates to:
  /// **'When it’s done'**
  String get careBasisDone;

  /// No description provided for @careBasisDue.
  ///
  /// In en, this message translates to:
  /// **'When it was due'**
  String get careBasisDue;

  /// No description provided for @careBasisHint.
  ///
  /// In en, this message translates to:
  /// **'When it was due suits renewals such as insurance.'**
  String get careBasisHint;

  /// No description provided for @careWarnDays.
  ///
  /// In en, this message translates to:
  /// **'Warn before the date (days)'**
  String get careWarnDays;

  /// No description provided for @careWarnDistance.
  ///
  /// In en, this message translates to:
  /// **'Warn before the distance ({unit})'**
  String careWarnDistance(String unit);

  /// No description provided for @careWarnHint.
  ///
  /// In en, this message translates to:
  /// **'Leave empty for automatic: {ahead} before.'**
  String careWarnHint(String ahead);

  /// No description provided for @careDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String careDays(int count);

  /// No description provided for @careBoth.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String careBoth(String first, String second);

  /// No description provided for @careWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get careWarning;

  /// No description provided for @careAhead.
  ///
  /// In en, this message translates to:
  /// **'{ahead} before'**
  String careAhead(String ahead);

  /// No description provided for @careEvery.
  ///
  /// In en, this message translates to:
  /// **'Every {interval}'**
  String careEvery(String interval);

  /// No description provided for @careEveryDay.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{day} other{{count} days}}'**
  String careEveryDay(int count);

  /// No description provided for @careEveryWeek.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{week} other{{count} weeks}}'**
  String careEveryWeek(int count);

  /// No description provided for @careEveryMonth.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{month} other{{count} months}}'**
  String careEveryMonth(int count);

  /// No description provided for @careEveryYear.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{year} other{{count} years}}'**
  String careEveryYear(int count);

  /// No description provided for @careCounts.
  ///
  /// In en, this message translates to:
  /// **'Counts from'**
  String get careCounts;

  /// No description provided for @carePause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get carePause;

  /// No description provided for @carePauseHint.
  ///
  /// In en, this message translates to:
  /// **'Stops warnings until you resume'**
  String get carePauseHint;

  /// No description provided for @carePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get carePaused;

  /// No description provided for @careResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get careResume;

  /// No description provided for @careReadingOld.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Reading 1 day old} other{Reading {count} days old}}'**
  String careReadingOld(int count);

  /// No description provided for @careReadingOldNote.
  ///
  /// In en, this message translates to:
  /// **'The last reading is {count} days old, so less distance may be left.'**
  String careReadingOldNote(int count);

  /// No description provided for @careUpdateReading.
  ///
  /// In en, this message translates to:
  /// **'Update odometer'**
  String get careUpdateReading;

  /// No description provided for @careUpdateReadingHint.
  ///
  /// In en, this message translates to:
  /// **'Shows how much distance is really left'**
  String get careUpdateReadingHint;

  /// No description provided for @careDeleteSchedule.
  ///
  /// In en, this message translates to:
  /// **'Delete schedule'**
  String get careDeleteSchedule;

  /// No description provided for @careDeleteScheduleAsk.
  ///
  /// In en, this message translates to:
  /// **'Delete this schedule for good? Past visits stay in History.'**
  String get careDeleteScheduleAsk;

  /// No description provided for @careFromRecord.
  ///
  /// In en, this message translates to:
  /// **'Schedule next time'**
  String get careFromRecord;

  /// No description provided for @careVisitNext.
  ///
  /// In en, this message translates to:
  /// **'Schedule the next one'**
  String get careVisitNext;

  /// No description provided for @careVisitNextHint.
  ///
  /// In en, this message translates to:
  /// **'Opens after you save this visit'**
  String get careVisitNextHint;

  /// No description provided for @careVisitLogged.
  ///
  /// In en, this message translates to:
  /// **'Visit saved. Now choose when it’s due again.'**
  String get careVisitLogged;

  /// No description provided for @careStaleAfter.
  ///
  /// In en, this message translates to:
  /// **'Flag old odometer readings after (days)'**
  String get careStaleAfter;

  /// No description provided for @careCompletes.
  ///
  /// In en, this message translates to:
  /// **'Completes'**
  String get careCompletes;

  /// No description provided for @careThen.
  ///
  /// In en, this message translates to:
  /// **'Next due {when}'**
  String careThen(String when);

  /// No description provided for @careCloses.
  ///
  /// In en, this message translates to:
  /// **'Closes this reminder'**
  String get careCloses;

  /// No description provided for @careAwaitsHere.
  ///
  /// In en, this message translates to:
  /// **'The distance counts once you add the odometer reading.'**
  String get careAwaitsHere;

  /// No description provided for @careTakenHint.
  ///
  /// In en, this message translates to:
  /// **'Already completed by another entry'**
  String get careTakenHint;

  /// No description provided for @careTaken.
  ///
  /// In en, this message translates to:
  /// **'{title} was already completed by another entry. This one didn’t move it again.'**
  String careTaken(String title);

  /// No description provided for @careTakenTag.
  ///
  /// In en, this message translates to:
  /// **'Reminder already completed'**
  String get careTakenTag;

  /// No description provided for @careVanished.
  ///
  /// In en, this message translates to:
  /// **'The reminder it completed had been deleted.'**
  String get careVanished;

  /// No description provided for @careCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed {titles}'**
  String careCompleted(String titles);

  /// No description provided for @careEarlier.
  ///
  /// In en, this message translates to:
  /// **'This was on {date}. Saving it also completes {titles}.'**
  String careEarlier(String date, String titles);

  /// No description provided for @careEarlierMoves.
  ///
  /// In en, this message translates to:
  /// **'This was on {date}. Saving it also moves {title} to {when}.'**
  String careEarlierMoves(String date, String title, String when);

  /// No description provided for @careCorrects.
  ///
  /// In en, this message translates to:
  /// **'Saving this also changes when {titles} is due next, unless you’ve moved it since.'**
  String careCorrects(String titles);

  /// No description provided for @careConfirmSave.
  ///
  /// In en, this message translates to:
  /// **'Confirm and save'**
  String get careConfirmSave;

  /// No description provided for @careReopens.
  ///
  /// In en, this message translates to:
  /// **'Any reminder it completed opens again unless you’ve changed its schedule since.'**
  String get careReopens;

  /// No description provided for @careLogWork.
  ///
  /// In en, this message translates to:
  /// **'Log this work'**
  String get careLogWork;

  /// No description provided for @careLogPayment.
  ///
  /// In en, this message translates to:
  /// **'Log this payment'**
  String get careLogPayment;

  /// No description provided for @careAddReading.
  ///
  /// In en, this message translates to:
  /// **'Add last reading'**
  String get careAddReading;

  /// No description provided for @careAddReadingHint.
  ///
  /// In en, this message translates to:
  /// **'Opens the entry that needs it'**
  String get careAddReadingHint;

  /// No description provided for @careProvisional.
  ///
  /// In en, this message translates to:
  /// **'You can change this reminder once the entry before it has synced.'**
  String get careProvisional;

  /// No description provided for @careKind.
  ///
  /// In en, this message translates to:
  /// **'What is it?'**
  String get careKind;

  /// No description provided for @careWork.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get careWork;

  /// No description provided for @carePayment.
  ///
  /// In en, this message translates to:
  /// **'Payment'**
  String get carePayment;

  /// No description provided for @careUsualAmount.
  ///
  /// In en, this message translates to:
  /// **'Usual amount (optional) ({currency})'**
  String careUsualAmount(String currency);

  /// No description provided for @careUsual.
  ///
  /// In en, this message translates to:
  /// **'Usual amount'**
  String get careUsual;

  /// No description provided for @careUsualHint.
  ///
  /// In en, this message translates to:
  /// **'Fills in the expense form. Only a saved payment counts as spending.'**
  String get careUsualHint;

  /// No description provided for @careRenewals.
  ///
  /// In en, this message translates to:
  /// **'Renewals keep their date, even when you pay early.'**
  String get careRenewals;

  /// No description provided for @careFromPayment.
  ///
  /// In en, this message translates to:
  /// **'From your payment on {date}'**
  String careFromPayment(String date);

  /// No description provided for @careReopensNamed.
  ///
  /// In en, this message translates to:
  /// **'Saving this opens {titles} again, unless you’ve changed its schedule since.'**
  String careReopensNamed(String titles);

  /// No description provided for @careDueDateHint.
  ///
  /// In en, this message translates to:
  /// **'Leave it empty to keep it under Planned.'**
  String get careDueDateHint;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @notificationsHint.
  ///
  /// In en, this message translates to:
  /// **'Count on Care, messages and odometer prompt'**
  String get notificationsHint;

  /// No description provided for @notifyInApp.
  ///
  /// In en, this message translates to:
  /// **'In the app'**
  String get notifyInApp;

  /// No description provided for @notifyCount.
  ///
  /// In en, this message translates to:
  /// **'Count on Care'**
  String get notifyCount;

  /// No description provided for @notifyCountHint.
  ///
  /// In en, this message translates to:
  /// **'How many things need attention. Snoozed and paused work is left out.'**
  String get notifyCountHint;

  /// No description provided for @notifyNtfy.
  ///
  /// In en, this message translates to:
  /// **'Messages with ntfy'**
  String get notifyNtfy;

  /// No description provided for @notifySend.
  ///
  /// In en, this message translates to:
  /// **'Send me messages'**
  String get notifySend;

  /// No description provided for @notifySendHint.
  ///
  /// In en, this message translates to:
  /// **'One each time something becomes due soon, due or overdue. Titles, dates and vehicle names pass through {server}.'**
  String notifySendHint(String server);

  /// No description provided for @notifyNoNtfy.
  ///
  /// In en, this message translates to:
  /// **'This installation doesn’t send messages now. Its administrator can turn ntfy on.'**
  String get notifyNoNtfy;

  /// No description provided for @notifyServer.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get notifyServer;

  /// No description provided for @notifyTopic.
  ///
  /// In en, this message translates to:
  /// **'Topic'**
  String get notifyTopic;

  /// No description provided for @notifySubscribe.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to this topic in the ntfy app. Whoever knows it can read the messages, so keep it to yourself.'**
  String get notifySubscribe;

  /// No description provided for @notifyCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy topic'**
  String get notifyCopy;

  /// No description provided for @notifyCopied.
  ///
  /// In en, this message translates to:
  /// **'Topic copied.'**
  String get notifyCopied;

  /// No description provided for @notifyNotCopied.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t copy the topic. Select it and copy it yourself.'**
  String get notifyNotCopied;

  /// No description provided for @notifyNewTopic.
  ///
  /// In en, this message translates to:
  /// **'New topic'**
  String get notifyNewTopic;

  /// No description provided for @notifyNewTopicAsk.
  ///
  /// In en, this message translates to:
  /// **'Your phone gets no more messages until it subscribes to the new topic.'**
  String get notifyNewTopicAsk;

  /// No description provided for @notifyNewTopicDone.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to the new topic in the ntfy app. The old one gets nothing more.'**
  String get notifyNewTopicDone;

  /// No description provided for @notifyLanguage.
  ///
  /// In en, this message translates to:
  /// **'Messages are in {language} and follow the time in {zone}.'**
  String notifyLanguage(String language, String zone);

  /// No description provided for @notifyFailing.
  ///
  /// In en, this message translates to:
  /// **'The last message may not have arrived. Care always shows what needs attention, and everything you logged is safe.'**
  String get notifyFailing;

  /// No description provided for @notifyNotHere.
  ///
  /// In en, this message translates to:
  /// **'Can’t open your notification settings. Check your connection.'**
  String get notifyNotHere;

  /// No description provided for @notifyWhich.
  ///
  /// In en, this message translates to:
  /// **'Which ones count'**
  String get notifyWhich;

  /// No description provided for @notifyAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get notifyAll;

  /// No description provided for @notifyChosen.
  ///
  /// In en, this message translates to:
  /// **'Only chosen'**
  String get notifyChosen;

  /// No description provided for @notifyOdometer.
  ///
  /// In en, this message translates to:
  /// **'Odometer prompt'**
  String get notifyOdometer;

  /// No description provided for @notifyOdometerEvery.
  ///
  /// In en, this message translates to:
  /// **'Ask for a reading every (days)'**
  String get notifyOdometerEvery;

  /// No description provided for @notifyOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get notifyOff;

  /// No description provided for @notifyOdometerHint.
  ///
  /// In en, this message translates to:
  /// **'Asks in Care, and with ntfy if it’s on. Never about a vehicle whose odometer you noted in that time.'**
  String get notifyOdometerHint;

  /// No description provided for @odometerNote.
  ///
  /// In en, this message translates to:
  /// **'Note the odometer'**
  String get odometerNote;

  /// No description provided for @odometerLast.
  ///
  /// In en, this message translates to:
  /// **'Last reading {date}'**
  String odometerLast(String date);

  /// No description provided for @exportHistory.
  ///
  /// In en, this message translates to:
  /// **'Export or print'**
  String get exportHistory;

  /// No description provided for @exportStats.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get exportStats;

  /// No description provided for @exportDates.
  ///
  /// In en, this message translates to:
  /// **'Dates'**
  String get exportDates;

  /// No description provided for @exportNoFilters.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get exportNoFilters;

  /// No description provided for @exportCsv.
  ///
  /// In en, this message translates to:
  /// **'Save as CSV'**
  String get exportCsv;

  /// No description provided for @exportCsvHint.
  ///
  /// In en, this message translates to:
  /// **'Every matching record, for a spreadsheet'**
  String get exportCsvHint;

  /// No description provided for @exportPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get exportPrint;

  /// No description provided for @exportPrintHint.
  ///
  /// In en, this message translates to:
  /// **'A simple page in a new tab'**
  String get exportPrintHint;

  /// No description provided for @exportRecords.
  ///
  /// In en, this message translates to:
  /// **'Save the records'**
  String get exportRecords;

  /// No description provided for @exportRecordsHint.
  ///
  /// In en, this message translates to:
  /// **'Every entry behind these results'**
  String get exportRecordsHint;

  /// No description provided for @exportResults.
  ///
  /// In en, this message translates to:
  /// **'Save the results'**
  String get exportResults;

  /// No description provided for @exportResultsHint.
  ///
  /// In en, this message translates to:
  /// **'Totals, rates and chart values'**
  String get exportResultsHint;

  /// No description provided for @exportAsEntered.
  ///
  /// In en, this message translates to:
  /// **'Amounts, readings and units stay as you entered them. Files are listed by name and are not included.'**
  String get exportAsEntered;

  /// No description provided for @exportWorkedOut.
  ///
  /// In en, this message translates to:
  /// **'The server works the results out again from every synced record.'**
  String get exportWorkedOut;

  /// No description provided for @exportWorking.
  ///
  /// In en, this message translates to:
  /// **'Preparing…'**
  String get exportWorking;

  /// No description provided for @exportWaiting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change is still on this device. It is left out until it syncs.} other{{count} changes are still on this device. They are left out until they sync.}}'**
  String exportWaiting(int count);

  /// No description provided for @exportSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {name}'**
  String exportSaved(String name);

  /// No description provided for @exportEmpty.
  ///
  /// In en, this message translates to:
  /// **'No records match. Nothing was saved.'**
  String get exportEmpty;

  /// No description provided for @exportOffline.
  ///
  /// In en, this message translates to:
  /// **'Can’t reach Odometrix. Connect, then try again. Nothing was saved.'**
  String get exportOffline;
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
