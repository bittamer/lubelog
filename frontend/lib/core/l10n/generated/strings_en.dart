// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'strings.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class StringsEn extends Strings {
  StringsEn([String locale = 'en']) : super(locale);

  @override
  String get calendarProgress => 'Calendar progress';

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
  String get homeEmpty => 'A name, a class and a powertrain are enough to start. Everything else can wait.';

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
  String get expenseAmount => 'Amount';

  @override
  String get expenseCategory => 'Category';

  @override
  String get expenseLabel => 'Custom label (optional)';

  @override
  String get expenseFrequent => 'Frequent choices';

  @override
  String get expenseParking => 'Parking';

  @override
  String get expenseInsurance => 'Insurance';

  @override
  String get expenseRegistrationTax => 'Registration and tax';

  @override
  String get expenseTolls => 'Tolls';

  @override
  String get expenseWashing => 'Washing and detailing';

  @override
  String get expenseAccessories => 'Accessories';

  @override
  String get expenseFines => 'Fines';

  @override
  String get expenseOther => 'Other';

  @override
  String get saveExpense => 'Save expense';

  @override
  String get expenseReading => 'Odometer (optional)';

  @override
  String get expenseAmountInvalid => 'Enter an amount with up to 14 whole digits and 3 decimal places.';

  @override
  String get expenseLabelInvalid => 'Use up to 80 characters.';

  @override
  String get expenseNoteInvalid => 'Use up to 5,000 characters.';

  @override
  String get expenseFailed => 'Expense not saved. Free some space or remove a file, then try again.';

  @override
  String get expenseCurrencyChanged =>
      'The garage currency changed. This payment remains on this device in its original currency.';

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
  String get observationText => 'Observation';

  @override
  String get saveNote => 'Save note';

  @override
  String get noteMissing => 'Write an observation.';

  @override
  String get noteLength => 'Limit the observation to 5000 characters and each tag to 100.';

  @override
  String get relatedOptional => 'Related record (optional)';

  @override
  String get noLink => 'No link';

  @override
  String get relatedRecord => 'Related record';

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
  String get exampleNote => 'Example figures. This browser keeps these choices for your account.';

  @override
  String get administration => 'Administration';

  @override
  String get administrationHint => 'Users, installation settings and health';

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
  String get registrationClosed => 'New accounts are closed here. Ask the person who runs Odometrix to add you.';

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

  @override
  String get vehicles => 'Vehicles';

  @override
  String get addVehicle => 'Add vehicle';

  @override
  String get manageVehicles => 'Manage vehicles';

  @override
  String get noActiveVehicles => 'No active vehicles';

  @override
  String get noActiveVehiclesHelp => 'Restore an archived vehicle or add another one.';

  @override
  String get openingVehicles => 'Opening your vehicles…';

  @override
  String get vehiclesUnreachable => 'Can’t open your vehicles. Check your connection.';

  @override
  String get vehicleGone => 'This vehicle isn’t in your garage.';

  @override
  String get addNeedsVehicle => 'Every record belongs to a vehicle, so add one first.';

  @override
  String get changeVehicle => 'Change vehicle';

  @override
  String get car => 'Car';

  @override
  String get motorcycle => 'Motorcycle';

  @override
  String get combustion => 'Combustion';

  @override
  String get hybrid => 'Hybrid';

  @override
  String get plugInHybrid => 'Plug-in hybrid';

  @override
  String get batteryElectric => 'Battery electric';

  @override
  String get noOdometer => 'No odometer reading yet';

  @override
  String get recentActivity => 'Recent activity';

  @override
  String get homeMetrics => 'Home metrics';

  @override
  String recordedRate(String unit) {
    return 'Recorded cost/$unit';
  }

  @override
  String get homeReading => 'Add a new odometer reading to measure distance this month.';

  @override
  String get homePending => 'Includes changes waiting to sync.';

  @override
  String get monthlySpend => 'Monthly spending';

  @override
  String get vehicleEmptyTitle => 'Nothing logged yet';

  @override
  String get vehicleEmpty =>
      'Your first record starts this vehicle’s history. A fill-up without an odometer reading counts too.';

  @override
  String get vehicleProfile => 'Vehicle profile';

  @override
  String get vehicleProfileHint => 'Details, ownership and archive';

  @override
  String get yourGarage => 'Your garage';

  @override
  String get currency => 'Currency';

  @override
  String get yourRole => 'Your role';

  @override
  String get roleMember => 'Member';

  @override
  String get roleViewer => 'Viewer';

  @override
  String get opening => 'Opening…';

  @override
  String get garageUnreachable => 'Can’t open your garage. Check your connection.';

  @override
  String get newVehicle => 'New vehicle';

  @override
  String get editRecord => 'Edit record';

  @override
  String get removeRecord => 'Delete record';

  @override
  String get removeRecordAsk => 'Delete this record and its files? This can’t be undone.';

  @override
  String get recordChanged => 'The record changed. Review it before deleting.';

  @override
  String get editOrphan => 'The original record is no longer available. This is your edit. It is excluded from totals.';

  @override
  String get recordStale => 'This record changed. Your edit is saved for review. Close to see the latest record.';

  @override
  String get recordOnline => 'Couldn’t confirm the change. Check your connection and try again.';

  @override
  String get recordRefused => 'You can’t change this record.';

  @override
  String get recordSending => 'Sync this record before changing it. An earlier upload may have reached the server.';

  @override
  String get reviewEdit => 'Review my edit';

  @override
  String get forgetEdit => 'Discard my edit';

  @override
  String get reviewNotice => 'These are your earlier changes. Saving replaces the version you just reviewed.';

  @override
  String get recordInvalid => 'Check the record and garage currency before saving.';

  @override
  String get recordFilesWaiting => 'Sync or remove pending files before deleting this record.';

  @override
  String get editVehicle => 'Edit vehicle';

  @override
  String get name => 'Name';

  @override
  String get nameMissing => 'Enter a name.';

  @override
  String get vehicleClass => 'Class';

  @override
  String get classMissing => 'Choose a class.';

  @override
  String get powertrain => 'Powertrain';

  @override
  String get powertrainMissing => 'Choose a powertrain.';

  @override
  String get photo => 'Photo';

  @override
  String photoHint(int limit) {
    return 'JPEG, PNG or WebP, up to $limit MB. Location data is removed.';
  }

  @override
  String get addPhoto => 'Add photo';

  @override
  String get replacePhoto => 'Replace photo';

  @override
  String get removePhoto => 'Remove photo';

  @override
  String photoTooLarge(int limit) {
    return 'That photo is too large. Choose one up to $limit MB and 64 megapixels.';
  }

  @override
  String get photoInvalid => 'That file can’t be used. Choose a JPEG, PNG or WebP photo.';

  @override
  String get specifications => 'Specifications';

  @override
  String get specificationsHint => 'Make, model, plate and capacity';

  @override
  String get ownership => 'Ownership';

  @override
  String get ownershipHint => 'Purchase and sale details';

  @override
  String get notes => 'Notes';

  @override
  String get make => 'Make';

  @override
  String get model => 'Model';

  @override
  String get year => 'Year';

  @override
  String get licensePlate => 'License plate';

  @override
  String get vin => 'VIN or frame number';

  @override
  String get fuelTank => 'Fuel tank';

  @override
  String get batteryCapacity => 'Battery capacity';

  @override
  String get purchaseDate => 'Purchase date';

  @override
  String get purchasePrice => 'Purchase price';

  @override
  String get purchaseOdometer => 'Odometer at purchase';

  @override
  String get saleDate => 'Sale date';

  @override
  String get salePrice => 'Sale price';

  @override
  String get saleOdometer => 'Odometer at sale';

  @override
  String get notSet => 'Not set';

  @override
  String clear(String field) {
    return 'Clear $field';
  }

  @override
  String inUnit(String field, String unit) {
    return '$field ($unit)';
  }

  @override
  String numberInvalid(String example) {
    return 'Enter a number, such as $example.';
  }

  @override
  String get yearInvalid => 'Enter a year from 1885 to 2100.';

  @override
  String get saleBeforePurchase => 'The sale can’t come before the purchase.';

  @override
  String get valueRefused => 'Check this value.';

  @override
  String get saveVehicle => 'Save vehicle';

  @override
  String get saveChanges => 'Save changes';

  @override
  String get saving => 'Saving…';

  @override
  String get checkFields => 'Some fields need attention.';

  @override
  String get saveUnreachable =>
      'Can’t confirm the save. Your entries are still here, and trying again won’t add a second vehicle.';

  @override
  String get saveFailed => 'Odometrix couldn’t save this. Your entries are still here. Try again.';

  @override
  String get photoNotSaved => 'The vehicle is saved, but its photo isn’t.';

  @override
  String get repeatRecord => 'Repeat';

  @override
  String get discardCapture => 'Discard this draft and its files?';

  @override
  String get draftFailed => 'Draft not saved. Check device storage before leaving.';

  @override
  String get draftExists => 'Finish the existing draft for this vehicle first.';

  @override
  String get draftRestored => 'These are your unsaved changes from before.';

  @override
  String get startOver => 'Start over';

  @override
  String get edit => 'Edit';

  @override
  String get archiveVehicle => 'Archive vehicle';

  @override
  String get archiveHint => 'Hides it from Home, the selector and Add. Its history is kept.';

  @override
  String get restoreVehicle => 'Restore vehicle';

  @override
  String get archived => 'Archived';

  @override
  String archivedOn(String date) {
    return 'Archived on $date. Its history is kept, and nothing new can be logged until you restore it.';
  }

  @override
  String get changeFailed => 'Can’t reach Odometrix, so nothing changed. Try again.';

  @override
  String get permanentDeletion => 'Permanent deletion';

  @override
  String get permanentDeletionHelp =>
      'Removes this vehicle and everything it holds. Archive it instead to keep its history.';

  @override
  String activeCount(int count) {
    return '$count active';
  }

  @override
  String archivedCount(int count) {
    return '$count archived';
  }

  @override
  String get sharedDeviceChoice => 'This is a shared device';

  @override
  String get sharedDeviceHint => 'Signs you out sooner when nobody is using it.';

  @override
  String get recoverTitle => 'Recover access';

  @override
  String get recoverHelp =>
      'This link signs you in once as an administrator. It’s used up when you continue, and that session ends sooner than usual.';

  @override
  String get recoverUse => 'Use recovery link';

  @override
  String get recoverUsing => 'Opening Odometrix…';

  @override
  String get recoverInvalid =>
      'This recovery link has expired or was already used. Ask the person who runs Odometrix for a new one.';

  @override
  String get goToSignIn => 'Go to sign in';

  @override
  String get sessions => 'Sessions and security';

  @override
  String get sessionsHint => 'Signed-in devices and your password';

  @override
  String get signedInDevices => 'Signed-in devices';

  @override
  String get openingSessions => 'Opening your devices…';

  @override
  String get sessionsUnreachable => 'Can’t open your devices. Check your connection.';

  @override
  String get thisDevice => 'This device';

  @override
  String get sharedDevice => 'Shared device';

  @override
  String get unknownDevice => 'Unknown device';

  @override
  String browserOn(String browser, String system) {
    return '$browser on $system';
  }

  @override
  String get recoveryLink => 'Recovery link';

  @override
  String get activeNow => 'Active now';

  @override
  String lastSeen(String when) {
    return 'Last seen $when';
  }

  @override
  String get endSession => 'Sign out';

  @override
  String endSessionOf(String device) {
    return 'Sign out $device';
  }

  @override
  String sessionEndedThere(String device) {
    return '$device is signed out.';
  }

  @override
  String get endOtherSessions => 'Sign out other devices';

  @override
  String get otherSessionsEnded => 'Your other devices are signed out.';

  @override
  String get onlyThisDevice => 'You’re signed in on this device only.';

  @override
  String get changePassword => 'Change password';

  @override
  String get newPassword => 'New password';

  @override
  String get newPasswordHint => 'At least 12 characters. Avoid your name and common passwords.';

  @override
  String get newPasswordRefused => 'Choose a longer, less common password.';

  @override
  String get alsoEndOthers => 'Sign out other devices too';

  @override
  String get passwordChanged => 'Your password is changed.';

  @override
  String get confirmTitle => 'Confirm it’s you';

  @override
  String get confirmPasswordHelp => 'Enter your password again to continue. Nothing changes until you do.';

  @override
  String get confirmContinue => 'Continue';

  @override
  String get confirming => 'Confirming…';

  @override
  String get confirmWrong => 'That password isn’t right. Try again.';

  @override
  String confirmWith(String provider) {
    return 'Confirm with $provider';
  }

  @override
  String confirmWithHelp(String provider) {
    return '$provider asks you to sign in again, then brings you back here.';
  }

  @override
  String get confirmImpossible =>
      'This session can’t be confirmed again. Ask the person who runs Odometrix for a new recovery link.';

  @override
  String get cancel => 'Cancel';

  @override
  String get confirmed => 'You’re confirmed. Choose what you wanted to do again.';

  @override
  String get confirmCancelled => 'You didn’t confirm, so nothing changed.';

  @override
  String confirmDifferent(String provider) {
    return 'That was a different $provider account. You’re still signed in here, and nothing changed.';
  }

  @override
  String get deletePermanently => 'Delete permanently';

  @override
  String deleteTitle(String name) {
    return 'Delete $name?';
  }

  @override
  String deleteWarning(String name) {
    return '$name, its records, documents and photo are removed for good. This can’t be undone.';
  }

  @override
  String deleteVehicle(String name) {
    return 'Delete $name permanently';
  }

  @override
  String get deleting => 'Deleting…';

  @override
  String keepVehicle(String name) {
    return 'Keep $name';
  }

  @override
  String deleteUnconfirmed(String name) {
    return 'Can’t confirm that $name is deleted. Check your connection and try again.';
  }

  @override
  String get odometerReading => 'Odometer reading';

  @override
  String get reading => 'Reading';

  @override
  String get readingMissing => 'Enter the reading on the odometer.';

  @override
  String readingTooLarge(String largest) {
    return 'Enter at most $largest.';
  }

  @override
  String get dateAndTime => 'Date and time';

  @override
  String get inFuture => 'Choose a time that has passed.';

  @override
  String get noteOptional => 'Note (optional)';

  @override
  String get saveReading => 'Save reading';

  @override
  String get meterQuestion => 'Odometer replaced or rolled over?';

  @override
  String get meterSame => 'No';

  @override
  String get meterReplaced => 'Replaced';

  @override
  String get meterRolledOver => 'Rolled over';

  @override
  String get readingNew => 'Reading on the new odometer';

  @override
  String oldEnd(String unit) {
    return 'Last reading of the old odometer ($unit)';
  }

  @override
  String get oldEndHelp => 'Leave it empty if nobody noted it. The distance up to the change then stays unknown.';

  @override
  String rollsOverAt(String unit) {
    return 'Rolls over at ($unit)';
  }

  @override
  String get rollsOverHelp => 'One more than the highest number it can show.';

  @override
  String get rollsOverMissing => 'Enter the number at which the odometer starts again.';

  @override
  String get rollsOverLow => 'Enter a number above the reading.';

  @override
  String readingBelow(String reading, String moment) {
    return 'Lower than the $reading of $moment. Check the number and the date, or say below if the odometer was replaced or rolled over.';
  }

  @override
  String readingAbove(String reading, String moment) {
    return 'Higher than the $reading of $moment. Check the number and the date.';
  }

  @override
  String changeBelow(String reading, String moment) {
    return 'The odometer already showed $reading on $moment. Check the numbers and the date.';
  }

  @override
  String get saveAnyway => 'Save anyway';

  @override
  String get vehicleDistance => 'Vehicle distance';

  @override
  String atLeast(String distance) {
    return 'At least $distance';
  }

  @override
  String get distanceUnknown => 'Some distance is unknown. History shows where.';

  @override
  String distanceThen(String distance) {
    return 'Vehicle distance $distance';
  }

  @override
  String distanceThenAtLeast(String distance) {
    return 'Vehicle distance at least $distance';
  }

  @override
  String replacedAt(String reading) {
    return 'Odometer replaced. The old one ended at $reading.';
  }

  @override
  String get replaced => 'Odometer replaced.';

  @override
  String rolledOverAt(String reading) {
    return 'Rolled over at $reading.';
  }

  @override
  String get problemOutOfLine => 'Doesn’t fit the readings around it, so it isn’t counted.';

  @override
  String get problemDrop => 'Lower than the reading before it. The distance in between is unknown.';

  @override
  String get problemChange => 'The odometer already showed more than that. The distance in between is unknown.';

  @override
  String get problemEnd => 'The old odometer’s last reading is missing, so the distance up to here is unknown.';

  @override
  String get vehicleMissing => 'Choose a vehicle.';

  @override
  String get notSavedHere =>
      'Not saved. This device couldn’t store the reading. Your entries are still here. Free some space, then try again.';

  @override
  String get storageUnavailable =>
      'This browser can’t store records safely, so nothing can be saved here. Free some space, update the browser or leave private browsing, then try again.';

  @override
  String get undoSave => 'Undo';

  @override
  String get entryRemoved => 'Entry removed';

  @override
  String get undoUnconfirmed => 'Couldn’t confirm removal. Check History after syncing.';

  @override
  String get savedHere => 'Saved on this device';

  @override
  String get saved => 'Saved';

  @override
  String get pending => 'Pending';

  @override
  String get notAccepted => 'Not accepted';

  @override
  String get refusedArchived => 'This vehicle is archived. Restore it, then sync again.';

  @override
  String get refusedAccess => 'You can no longer add records to this garage.';

  @override
  String get refusedConflict => 'The server already has a different record under this one’s ID.';

  @override
  String get refusedOther => 'The server didn’t accept this record. It’s still on this device.';

  @override
  String get historyUnreadable => 'Can’t open the records on this device.';

  @override
  String get historyUnreachable => 'Can’t reach Odometrix, so your earlier records aren’t here yet.';

  @override
  String get openingRecords => 'Opening your records…';

  @override
  String get syncStorageTitle => 'Sync and storage';

  @override
  String get pendingRecords => 'Unsynced records';

  @override
  String get pendingFiles => 'Unsynced files';

  @override
  String get pendingDrafts => 'Drafts and edits';

  @override
  String get cachedFiles => 'Cached files';

  @override
  String get clearCopies => 'Clear cached data';

  @override
  String get clearHelp =>
      'Sync again to restore offline history. Drafts, edits and unsynced records and files stay here.';

  @override
  String get clearDone => 'Cached data cleared. Sync to refresh your history.';

  @override
  String get clearFailed => 'Couldn’t clear all copies. Your unsynced work is safe. Try again.';

  @override
  String get cleanupFailed =>
      'Signed out, but some data may remain on this device. Sign in with the same account to review it.';

  @override
  String get pendingWarning =>
      'Some work is only on this device. Sync sends saved records and files. Drafts and proposed edits need your review.';

  @override
  String get syncSignOut => 'Sync and sign out';

  @override
  String get exportPending => 'Export unsynced work';

  @override
  String get exportCheck => 'Check your private JSON download before discarding anything. The app can’t import it.';

  @override
  String get exportFailed => 'The server couldn’t make this file. Nothing was saved. Try again later.';

  @override
  String get discardSignOut => 'Discard and sign out';

  @override
  String get discardWarning =>
      'Permanently delete the drafts, edits and unsynced copies on this device? Anything already sent stays on the server.';

  @override
  String get confirmDiscardSignOut => 'Delete local work and sign out';

  @override
  String get sync => 'Sync';

  @override
  String get syncStatus => 'Status';

  @override
  String get syncOffline => 'Can’t reach Odometrix';

  @override
  String get syncStorage => 'This device’s storage failed';

  @override
  String get syncVersion => 'Another version is open';

  @override
  String get syncLabelVersion => 'Sync: another version is open';

  @override
  String get otherVersion =>
      'Another version of Odometrix has this device’s records open or changed them last. Close its other windows, then reopen it while online. Nothing was removed.';

  @override
  String get notSavedVersion =>
      'Not saved. Another version of Odometrix has this device’s records open or changed them last. Close its other windows, then reopen it while online.';

  @override
  String get unreadableEntry => 'Entry from another version';

  @override
  String get unreadableHelp =>
      'This version of Odometrix can’t read it, so it was not sent. It stays on this device and goes out by itself once a version that knows it opens. Export keeps a copy with its files.';

  @override
  String get syncDone => 'Everything is synced';

  @override
  String get syncWaiting => 'Not synced yet';

  @override
  String get syncing => 'Syncing…';

  @override
  String get syncCount => 'Waiting to sync';

  @override
  String get syncRefusedCount => 'Not accepted';

  @override
  String get syncLast => 'Last synced';

  @override
  String get never => 'Never';

  @override
  String get syncNow => 'Sync now';

  @override
  String get syncSafe => 'What’s waiting is safe on this device and goes out by itself once the connection returns.';

  @override
  String get syncRefusedHelp => 'The record or file itself shows why it wasn’t accepted.';

  @override
  String syncLabel(int count) {
    return 'Sync: $count waiting';
  }

  @override
  String syncLabelRefused(int count) {
    return 'Sync: $count not accepted';
  }

  @override
  String get syncLabelStorage => 'Sync: this device’s storage failed';

  @override
  String get syncLabelOffline => 'Sync: can’t reach Odometrix';

  @override
  String get copyLocked =>
      'This device hasn’t reached Odometrix for too long, so its copy of your garage is locked. Connect to open it. Unsynced records are kept.';

  @override
  String get vehiclesNotHere =>
      'Your vehicles aren’t on this device yet. Connect to Odometrix once, and they open without it from then on.';

  @override
  String get partial => 'Partial';

  @override
  String recordsAway(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count records aren’t on this device',
      one: '1 record isn’t on this device',
    );
    return '$_temp0';
  }

  @override
  String recordCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count records', one: '1 record');
    return '$_temp0';
  }

  @override
  String counted(String when) {
    return 'Counted $when.';
  }

  @override
  String get archivedOnDemand => 'Archived vehicles load when you ask.';

  @override
  String get archivedUncounted => 'Records of archived vehicles aren’t on this device, so some months may be partial.';

  @override
  String archivedLoadFailed(String name) {
    return 'Can’t reach Odometrix. $name’s records load once you’re connected.';
  }

  @override
  String get recordsNotHere => 'These records aren’t on this device yet. Connect to Odometrix to load them.';

  @override
  String get loading => 'Loading…';

  @override
  String get storageKept => 'Protected';

  @override
  String get storageEvictable => 'The browser may clear it';

  @override
  String get storage => 'Storage';

  @override
  String get syncCopy => 'Until Odometrix answers, you see this device’s copy from the last sync.';

  @override
  String get files => 'Receipts and documents';

  @override
  String get filesOptional => 'Receipts and documents (optional)';

  @override
  String filesHint(int limit) {
    return 'Photos and PDFs, up to $limit MB each. Location data is removed from photos.';
  }

  @override
  String get takePhoto => 'Take photo';

  @override
  String get chooseFiles => 'Choose files';

  @override
  String get photoFile => 'Photo';

  @override
  String fileNotUsable(String name) {
    return '“$name” isn’t a photo or a PDF.';
  }

  @override
  String fileTooLarge(String name, int limit) {
    return '“$name” is larger than $limit MB.';
  }

  @override
  String get filesUnreadable => 'Those files couldn’t be read. Choose them again.';

  @override
  String openFile(String name) {
    return 'Open $name';
  }

  @override
  String removeFile(String name) {
    return 'Remove $name';
  }

  @override
  String removeFileAsk(String name) {
    return 'Remove “$name” for good?';
  }

  @override
  String get remove => 'Remove';

  @override
  String get removing => 'Removing…';

  @override
  String get keep => 'Keep';

  @override
  String get removeFileFailed => 'Can’t reach Odometrix, so this file wasn’t removed. Try again.';

  @override
  String get removeFileRefused => 'You can’t remove files from this garage.';

  @override
  String fileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count files', one: '1 file');
    return '$_temp0';
  }

  @override
  String get documents => 'Documents';

  @override
  String get documentsHint => 'Registration, insurance and other papers of this vehicle.';

  @override
  String get notStored => 'Not stored';

  @override
  String filesNotStored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This device couldn’t store $count files. Free some space, then try again.',
      one: 'This device couldn’t store 1 file. Free some space, then try again.',
    );
    return '$_temp0';
  }

  @override
  String get notSavedWithFiles =>
      'Not saved. This device couldn’t store the reading and its files. Your entries are still here. Free some space or remove a file, then try again.';

  @override
  String get fileRefused => 'The server didn’t accept this file. It’s still on this device.';

  @override
  String get fileRefusedAccess => 'You can no longer add files to this garage.';

  @override
  String get fileRefusedLarge => 'The server doesn’t take files this large. It’s still on this device.';

  @override
  String get fileLost => 'This device lost the file before it could be sent. Remove it and add it again.';

  @override
  String get openingFile => 'Opening the file…';

  @override
  String get fileAway => 'This file isn’t on this device, and Odometrix can’t be reached.';

  @override
  String get fileGone => 'This file isn’t in your garage any more.';

  @override
  String get fileNoPreview => 'This file can’t be shown here. Save a copy to open it in another app.';

  @override
  String get saveCopy => 'Save a copy';

  @override
  String pageOf(int page, int count) {
    return 'Page $page of $count';
  }

  @override
  String get previousPage => 'Previous page';

  @override
  String get nextPage => 'Next page';

  @override
  String get recordGone => 'This record isn’t on this device.';

  @override
  String get maintenanceAll => 'All tasks';

  @override
  String get maintenanceEmpty => 'Service frequency';

  @override
  String get maintenanceNoVisits => 'No matching visits on this device for this period.';

  @override
  String get maintenanceInvoices => 'Recorded invoice totals';

  @override
  String get maintenanceWhole => 'Includes the entire invoice for each matching visit.';

  @override
  String maintenanceVisits(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count visits', one: '1 visit');
    return '$_temp0';
  }

  @override
  String maintenanceUnknown(int count) {
    return 'Missing totals · $count';
  }

  @override
  String maintenanceSince(Object date) {
    return 'Last visit on $date';
  }

  @override
  String maintenanceElapsed(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count days', one: '1 day');
    return '$_temp0';
  }

  @override
  String maintenanceThrough(Object date, Object value) {
    return '$value through $date';
  }

  @override
  String maintenancePrevious(Object interval) {
    return 'Since previous visit · $interval';
  }

  @override
  String get maintenanceFrequency => 'Visits';

  @override
  String get maintenanceTrend => 'Visits and spending';

  @override
  String get maintenanceHistory => 'Matching visits';

  @override
  String get visitService => 'Service';

  @override
  String get visitRepair => 'Repair';

  @override
  String get visitUpgrade => 'Upgrade';

  @override
  String get visitKind => 'Visit type';

  @override
  String get visitWork => 'Work performed';

  @override
  String get visitTotal => 'Total';

  @override
  String get visitPriceHint => 'Leave blank if unknown. Enter 0 for free work.';

  @override
  String get visitReading => 'Odometer (optional)';

  @override
  String get visitMore => 'Workshop, tasks and more';

  @override
  String get visitHint => 'Item amounts never change the total.';

  @override
  String get visitWorkshop => 'Workshop';

  @override
  String get visitTags => 'Tags (comma separated)';

  @override
  String get visitTask => 'Task';

  @override
  String get visitAdd => 'Add task';

  @override
  String get visitAmount => 'Amount';

  @override
  String get visitOil => 'Oil change';

  @override
  String get visitChain => 'Chain service';

  @override
  String get visitTires => 'Tire replacement';

  @override
  String get visitRotate => 'Tire rotation';

  @override
  String get visitBrakes => 'Brake service';

  @override
  String get visitBattery => 'Battery check';

  @override
  String get visitSave => 'Save visit';

  @override
  String get visitMissing => 'Describe the work performed.';

  @override
  String get visitInvalid => 'Check each task and amount. Use up to 14 whole digits and 3 decimal places.';

  @override
  String get visitLength => 'Limit descriptions and workshop to 200 characters, each tag to 100 and notes to 5000.';

  @override
  String get visitUnknown => 'Total unknown';

  @override
  String get visitFree => 'Free';

  @override
  String get visitFailed => 'Not saved. Your entries are still here. Free some space or remove a file and try again.';

  @override
  String get visitDate => 'Date';

  @override
  String get visitTime => 'Time';

  @override
  String visitBelow(String reading, String moment) {
    return 'Lower than the $reading of $moment. Check the number and date.';
  }

  @override
  String get logFuel => 'Log fuel';

  @override
  String get saveFuel => 'Save fuel';

  @override
  String get fuelGrade => 'Fuel grade';

  @override
  String get fuelTotal => 'Total';

  @override
  String get fuelVolume => 'Volume';

  @override
  String get fuelPrice => 'Price';

  @override
  String get fuelStation => 'Station';

  @override
  String get fuelLevel => 'Tank after filling';

  @override
  String get fillUnknown => 'Unknown';

  @override
  String get fillFull => 'Full';

  @override
  String get fillPartial => 'Partial';

  @override
  String get fuelMissed => 'Missed a previous fill-up';

  @override
  String get fuelCalculated => 'Calculated';

  @override
  String get previousPrice => 'Use previous price';

  @override
  String get fuelRequired => 'Enter a volume or total.';

  @override
  String get fuelInvalid =>
      'Check the amounts. Use a positive volume, up to six decimal places for volume and price, and three for total.';

  @override
  String get fuelTooLong => 'Use up to 100 characters for grade and 200 for station.';

  @override
  String get fuelReading => 'Odometer (optional)';

  @override
  String get fuelUnavailable => 'Choose a vehicle that takes fuel.';

  @override
  String get logCharging => 'Log charging';

  @override
  String get saveCharging => 'Save charging session';

  @override
  String get chargeLocation => 'Charging location';

  @override
  String get chargeHome => 'Home';

  @override
  String get chargePublic => 'Public';

  @override
  String get chargeWork => 'Work';

  @override
  String get chargeOther => 'Other';

  @override
  String get chargeEnergy => 'Energy delivered (kWh)';

  @override
  String get chargeTariff => 'Tariff per kWh';

  @override
  String get chargeReuse => 'Reuse tariff';

  @override
  String get chargeTotal => 'Total cost';

  @override
  String get chargeFree => 'Enter 0 for a free session.';

  @override
  String get chargeCalculated => 'Calculated total';

  @override
  String get chargePower => 'Power (kW)';

  @override
  String get chargeMinutes => 'Duration (min)';

  @override
  String get chargeStart => 'Battery start (%)';

  @override
  String get chargeEnd => 'Battery end (%)';

  @override
  String get chargeCurrent => 'Current';

  @override
  String get chargeUnknown => 'Unknown';

  @override
  String get chargeOdometer => 'Odometer (optional)';

  @override
  String get chargeVehicle => 'Choose a battery electric or plug-in hybrid vehicle.';

  @override
  String get chargeNotSaved =>
      'Not saved. This device couldn’t store the charging session. Your entries are still here. Free some space, then try again.';

  @override
  String get chargeRequired => 'Enter energy or the total cost, including 0 for free.';

  @override
  String get chargeInvalid => 'Check the value for';

  @override
  String get needsAttention => 'Needs attention';

  @override
  String needsAttentionHint(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items to review',
      one: '1 item to review',
      zero: 'Nothing to review',
    );
    return '$_temp0';
  }

  @override
  String get needsAttentionEmptyTitle => 'Nothing needs attention';

  @override
  String get needsAttentionEmpty =>
      'Rejected entries, stale edits and likely duplicates appear here when your decision is needed.';

  @override
  String syncLabelAttention(int count) {
    return 'Sync: $count need attention';
  }

  @override
  String notAcceptedSection(int count) {
    return 'Not accepted ($count)';
  }

  @override
  String staleEditsSection(int count) {
    return 'Saved edits ($count)';
  }

  @override
  String likelyDuplicatesSection(int count) {
    return 'Likely duplicates ($count)';
  }

  @override
  String get likelyDuplicate => 'Likely duplicate';

  @override
  String get affectedFields => 'Affected fields';

  @override
  String get provisionalEffects => 'Provisional effects';

  @override
  String get attachedFiles => 'Attached files';

  @override
  String get fieldVehicle => 'Vehicle';

  @override
  String get fieldCurrency => 'Currency';

  @override
  String get fieldAmount => 'Amount';

  @override
  String get fieldReading => 'Odometer';

  @override
  String get fieldDateTime => 'Date and time';

  @override
  String get fieldFuel => 'Fuel details';

  @override
  String get fieldCharging => 'Charging details';

  @override
  String get fieldMaintenance => 'Maintenance details';

  @override
  String get fieldExpense => 'Expense details';

  @override
  String get fieldNotes => 'Notes';

  @override
  String get fieldRelatedRecord => 'Related record';

  @override
  String get fieldSubmissionId => 'Submission ID';

  @override
  String get fieldAccess => 'Garage access';

  @override
  String get fieldSession => 'Session';

  @override
  String get fieldFileSize => 'File size';

  @override
  String get fieldFileType => 'File type';

  @override
  String get fieldStoredFile => 'Stored file';

  @override
  String get fieldFileId => 'File ID';

  @override
  String get fieldRecordDetails => 'Record details';

  @override
  String get effectHistory => 'Local history';

  @override
  String get effectSpending => 'Spending totals';

  @override
  String get effectFuelEfficiency => 'Fuel efficiency';

  @override
  String get effectChargingEfficiency => 'Charging efficiency';

  @override
  String get effectDistance => 'Odometer and distance';

  @override
  String effectWaitingFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attached files waiting',
      one: '1 attached file waiting',
    );
    return '$_temp0';
  }

  @override
  String get effectLocalFileOnly => 'Stored only on this device; not on other devices';

  @override
  String get effectSeparateEdit => 'Saved separately on this device; excluded from History and totals';

  @override
  String get refusedPowertrain =>
      'This vehicle doesn’t support this energy type. Move this entry to a compatible active vehicle or discard it.';

  @override
  String get refusedNotFound =>
      'This vehicle is no longer available on the server. Move this entry to an active vehicle, export or discard it.';

  @override
  String get refusedRelated => 'The linked record is no longer available. Correct the link or discard this entry.';

  @override
  String get refusedSession =>
      'Your session expired before this entry could sync. Sign in again to keep and upload it.';

  @override
  String get refusedFields =>
      'Some fields weren’t accepted by the server. Review and correct them, or export before discarding.';

  @override
  String get refusedConflictHelp =>
      'The server already has a different record under this submission ID. Correct saves it under a new ID and keeps its files.';

  @override
  String get refusedFileConflict =>
      'The server already has a different file under this ID. Retry saves it under a new ID.';

  @override
  String get correctEntry => 'Correct';

  @override
  String get retryEntry => 'Retry';

  @override
  String get signInAgain => 'Sign in again';

  @override
  String get signInPermissionHelp =>
      'This session is still active without write access. Export your work or sign in with an authorized account from Settings.';

  @override
  String get moveToVehicle => 'Move to another vehicle';

  @override
  String get chooseNewVehicle => 'Choose an active vehicle';

  @override
  String get openVehicle => 'Open vehicle';

  @override
  String get openEntry => 'Open entry';

  @override
  String get openFileLabel => 'Open file';

  @override
  String get exportEntry => 'Export';

  @override
  String get discardEntry => 'Discard';

  @override
  String get discardEntryAsk => 'Permanently discard this entry from this device? This can’t be undone.';

  @override
  String discardEntryFilesAsk(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Permanently discard this entry and its $count attached files from this device? This can’t be undone.',
      one: 'Permanently discard this entry and its 1 attached file from this device? This can’t be undone.',
    );
    return '$_temp0';
  }

  @override
  String discardFileAsk(String name) {
    return 'Permanently discard “$name” from this device? This can’t be undone.';
  }

  @override
  String get confirmDiscard => 'Discard permanently';

  @override
  String get duplicateReason =>
      'Entered separately with different submission IDs (not a retry). Nothing is merged or deleted automatically.';

  @override
  String get duplicateSameTime => 'Same minute';

  @override
  String duplicateMinutesApart(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count min apart', one: '1 min apart');
    return '$_temp0';
  }

  @override
  String duplicateHoursApart(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count hr apart', one: '1 hr apart');
    return '$_temp0';
  }

  @override
  String get keepBoth => 'Keep both';

  @override
  String get removeThisEntry => 'Remove this entry';

  @override
  String get removeDuplicateAsk => 'Remove this entry from History? The other entry and its files stay untouched.';

  @override
  String removeDuplicateFilesAsk(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Remove this entry and its $count attached files? Open it first if you want to save a copy. The other entry stays untouched.',
      one: 'Remove this entry and its 1 attached file? Open it first if you want to save a copy. The other entry stays untouched.',
    );
    return '$_temp0';
  }

  @override
  String get synced => 'Synced';

  @override
  String get noFiles => 'None';

  @override
  String get compareVehicle => 'Vehicle';

  @override
  String get compareType => 'Type';

  @override
  String get compareTime => 'Time';

  @override
  String get compareCost => 'Cost';

  @override
  String get compareReading => 'Reading';

  @override
  String get compareFiles => 'Files';

  @override
  String get openNeedsAttention => 'Open Needs attention';

  @override
  String currencyUpdatedNotice(String oldCurrency, String newCurrency) {
    return 'This entry was saved in $oldCurrency. Saving updates it to $newCurrency — check the amount first.';
  }

  @override
  String reassignedNotice(String vehicle) {
    return 'Moved to $vehicle and queued to sync.';
  }

  @override
  String get staleEditChanged =>
      'The server record changed on another device. Review your edit against the latest version, export or discard it.';

  @override
  String get staleEditGone => 'The original record was deleted. Review, export or discard your saved edit.';

  @override
  String get unknownVehicle => 'Unavailable vehicle';

  @override
  String get garageName => 'Garage name';

  @override
  String get garageNameMissing => 'Enter a garage name.';

  @override
  String get garageNameTooLong => 'Use up to 80 characters.';

  @override
  String get currencyInvalid => 'Enter a three-letter ISO 4217 code such as IDR or USD.';

  @override
  String get currencyHint => 'Three-letter ISO 4217 code. Locks once you save the first record with an amount.';

  @override
  String get currencyLocked => 'Locked';

  @override
  String currencyLockedHelp(String code) {
    return 'Currency is locked to $code because this garage has recorded amounts. Recorded amounts keep their original currency and are never converted or relabeled.';
  }

  @override
  String get garageOwnerOnly => 'Only the garage owner can change the name or currency.';

  @override
  String get garageSaved => 'Garage settings saved.';

  @override
  String get garageSaveOffline =>
      'Can’t reach Odometrix, so garage settings weren’t changed. Check your connection and try again.';

  @override
  String get garageSettingsHint => 'Name and currency';

  @override
  String get documentsSettingsHint => 'Vehicle profiles, registration and insurance';

  @override
  String get syncStorageHint => 'Offline copies and safe clearing';

  @override
  String cachedFilesSummary(String size) {
    return 'Cached files: $size';
  }

  @override
  String get recordedSpending => 'Recorded spending';

  @override
  String get historySearchLabel => 'Search history';

  @override
  String get historySearchHint => 'Search description, workshop, station, tags';

  @override
  String get filters => 'Filters';

  @override
  String get clearFilters => 'Clear filters';

  @override
  String get clearSearch => 'Clear search';

  @override
  String get recordTypeFilter => 'Record type';

  @override
  String get maintenanceCategoryFilter => 'Maintenance category';

  @override
  String get expenseCategoryFilter => 'Expense category';

  @override
  String get tagsFilter => 'Tags';

  @override
  String get fuelGradeFilter => 'Fuel grade';

  @override
  String get dateRangeFilter => 'Date range';

  @override
  String get dateRangeAll => 'All time';

  @override
  String get dateRangeThisMonth => 'This month';

  @override
  String get dateRangeLastMonth => 'Last month';

  @override
  String get dateRangeLast3Months => 'Last 3 months';

  @override
  String get dateRangeLast6Months => 'Last 6 months';

  @override
  String get dateRangeLast12Months => 'Last 12 months';

  @override
  String get dateRangeThisYear => 'This year';

  @override
  String get dateRangeCustom => 'Custom';

  @override
  String get startDate => 'Start date';

  @override
  String get endDate => 'End date';

  @override
  String get historyNoMatchesTitle => 'No matching records';

  @override
  String get historyNoMatches => 'No records match your current search or filters.';

  @override
  String get historyTableDate => 'Date';

  @override
  String get historyTableVehicle => 'Vehicle';

  @override
  String get historyTableSummary => 'Type / Summary';

  @override
  String get historyTableMeasure => 'Odometer / Qty';

  @override
  String get historyTableStatus => 'Status / Files';

  @override
  String get historyTableAmount => 'Recorded amount';

  @override
  String historyFilterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count active filters',
      one: '1 active filter',
    );
    return '$_temp0';
  }

  @override
  String historyMatchingCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matching records',
      one: '1 matching record',
    );
    return '$_temp0';
  }

  @override
  String historyCustomRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String historyFromDate(String date) {
    return 'From $date';
  }

  @override
  String historyUntilDate(String date) {
    return 'Until $date';
  }

  @override
  String get statsTabCosts => 'Costs';

  @override
  String get statsTabEnergy => 'Energy';

  @override
  String get statsTabDistance => 'Distance';

  @override
  String get statsTabMaintenance => 'Maintenance';

  @override
  String get statsPeriod => 'Period';

  @override
  String get statsPeriodThisMonth => 'This month';

  @override
  String get statsPeriodLastMonth => 'Last month';

  @override
  String get statsPeriodLast3Months => 'Last 3 months';

  @override
  String get statsPeriodLast6Months => 'Last 6 months';

  @override
  String get statsPeriodLast12Months => 'Last 12 months';

  @override
  String get statsPeriodThisYear => 'This year';

  @override
  String get statsPeriodAllTime => 'All time';

  @override
  String get statsPeriodCustom => 'Custom dates';

  @override
  String get statsStartDate => 'Start date';

  @override
  String get statsEndDate => 'End date';

  @override
  String get statsApplyDates => 'Apply dates';

  @override
  String get statsDateOrderError => 'End date must be on or after the start date.';

  @override
  String get statsActiveOnly => 'Active only';

  @override
  String get statsDistanceCovered => 'Distance covered';

  @override
  String statsCoveredRange(String start, String end) {
    return 'Covered $start – $end';
  }

  @override
  String statsCoveredSingle(String date) {
    return 'Covered $date';
  }

  @override
  String get statsEstimatedBoundary => 'Estimated boundary';

  @override
  String get statsMinimumGap => 'At least · meter gap in period';

  @override
  String get statsPartialHistory => 'Partial offline history';

  @override
  String get statsIncompleteHistory =>
      'Offline history on this device is incomplete. Totals may omit unloaded records until synced.';

  @override
  String get statsDailyUsage => 'Daily usage';

  @override
  String get statsWeeklyUsage => 'Weekly usage';

  @override
  String get statsMonthlyUsage => 'Monthly usage';

  @override
  String get statsYearlyUsage => 'Yearly usage';

  @override
  String get statsTapToInspect => 'Tap a bar to inspect';

  @override
  String get statsNoCoverage => 'No coverage';

  @override
  String get statsByVehicle => 'By vehicle';

  @override
  String get statsMeterHistory => 'Meter history';

  @override
  String get statsBoundaryReading => 'Boundary reading';

  @override
  String get statsNeedMoreReadingsTitle => 'Need another reading';

  @override
  String get statsNeedMoreReadings =>
      'One reading shows the odometer, not how far you travelled. Add another reading to see distance and trends here.';

  @override
  String get statsDiscontinuityOnlyTitle => 'Distance unknown in this period';

  @override
  String get statsDiscontinuityOnly =>
      'An unresolved odometer drop or replacement covers this range, so no distance is guessed.';

  @override
  String get costEnergy => 'Energy';

  @override
  String get costRunning => 'Running';

  @override
  String get costTotal => 'Total';

  @override
  String get costIncludes =>
      'Energy includes fuel and charging. Running adds maintenance. Total adds standalone expenses.';

  @override
  String get costEmpty => 'No recorded amounts in this period.';

  @override
  String get costCoverage => 'Rates need continuous distance coverage for the same period.';

  @override
  String get costArchived => 'Archived history unverified';

  @override
  String get costCurrency => 'Amounts in other currencies are excluded.';

  @override
  String get costCategories => 'By category';

  @override
  String get costTrend => 'Spending trend';

  @override
  String get costPending => 'Includes pending payments';

  @override
  String get statsChargingCosts => 'Recorded energy costs';

  @override
  String get statsChargingEmpty => 'No fuel or charging records in this period';

  @override
  String get statsChargingMixed => 'Distance can’t be split by energy source.';

  @override
  String get statsChargingPartial => 'Partial coverage';

  @override
  String get statsChargingShow => 'View energy records';

  @override
  String get statsChargingHide => 'Hide energy records';

  @override
  String get statsChargingUnmatched => 'No matching distance';

  @override
  String get statsChargingMissing => 'Some inputs or prices are missing.';

  @override
  String get statsFuelEconomy => 'Fuel economy';

  @override
  String get statsFuelPeriod => 'Intervals ending with a full tank in this period';

  @override
  String get statsFuelSparse =>
      'Economy needs two full tanks with odometer readings and a volume for every fill after the first.';

  @override
  String get statsFuelPrice => 'Average unit price';

  @override
  String get statsFuelMixed => 'Mixed grades';

  @override
  String get statsFuelUnnamed => 'Unspecified grade';

  @override
  String get statsFuelOpening => 'Opening tank · volume excluded';

  @override
  String get statsFuelClosing => 'Closing tank';

  @override
  String get statsFuelAll => 'All grades';

  @override
  String get statsFuelHybrid =>
      'A plug-in hybrid can also run on electricity, so distance per fuel unit is unavailable.';

  @override
  String get careAdd => 'Add reminder';

  @override
  String get careUpcoming => 'Upcoming';

  @override
  String get carePlanned => 'Planned';

  @override
  String careGroup(String name, int count) {
    return '$name · $count';
  }

  @override
  String get careOverdue => 'Overdue';

  @override
  String get careDue => 'Due';

  @override
  String get careDueSoon => 'Due soon';

  @override
  String get careOnTrack => 'On track';

  @override
  String get careNoDue => 'No due date';

  @override
  String get careToday => 'Today';

  @override
  String careDaysLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count days left', one: '1 day left');
    return '$_temp0';
  }

  @override
  String careDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count days ago', one: '1 day ago');
    return '$_temp0';
  }

  @override
  String careDistanceLeft(String distance) {
    return '$distance left';
  }

  @override
  String careDistancePast(String distance) {
    return '$distance past';
  }

  @override
  String get careDistanceReached => 'Distance reached';

  @override
  String get careNeedsReading => 'Add an odometer reading to see the distance left';

  @override
  String careEither(String first, String second) {
    return '$first or $second';
  }

  @override
  String careSnoozed(String date) {
    return 'Snoozed until $date';
  }

  @override
  String get careLastReading => 'Last reading';

  @override
  String get careFinish => 'Mark done';

  @override
  String get careFinishAsk => 'Mark this done? Nothing is added to History or spending.';

  @override
  String get careFinished => 'Done';

  @override
  String get careSnooze => 'Snooze';

  @override
  String get careSnoozeHint => 'Pauses its alerts. What makes it due stays the same.';

  @override
  String get careSnoozeUntil => 'Snooze until';

  @override
  String get careTomorrow => 'Tomorrow';

  @override
  String get careNextWeek => 'In a week';

  @override
  String get careChooseDate => 'Choose a date';

  @override
  String get careWake => 'End snooze';

  @override
  String get careReschedule => 'Reschedule';

  @override
  String get careSchedule => 'Schedule';

  @override
  String get careRescheduleHint => 'Change the date or distance';

  @override
  String get careEditHint => 'Title, notes and when it is due';

  @override
  String get careDelete => 'Delete reminder';

  @override
  String get careDeleteAsk => 'Delete this reminder for good?';

  @override
  String get careReminder => 'Reminder';

  @override
  String get careEdit => 'Edit reminder';

  @override
  String get careTitle => 'What needs doing?';

  @override
  String get careTitleMissing => 'Say what needs doing.';

  @override
  String get careTitleLong => 'Use up to 200 characters.';

  @override
  String get careDueDate => 'Due date (optional)';

  @override
  String careDueOdometer(String unit) {
    return 'Due at odometer (optional) ($unit)';
  }

  @override
  String get careDueHint => 'Leave both empty to keep it under Planned. With both, whichever comes first counts.';

  @override
  String get careSave => 'Save reminder';

  @override
  String get careSaved => 'Saved in Care';

  @override
  String get careFromNote => 'Create reminder';

  @override
  String get careGone => 'This reminder is gone. It was done or deleted.';

  @override
  String get careChanged => 'This reminder changed on another device. Look at it again before you change it.';

  @override
  String get careRefused => 'You can’t change this reminder.';

  @override
  String get careUnconfirmed => 'Can’t reach Odometrix. Changing reminders needs a connection. Try again.';

  @override
  String get careOpening => 'Opening your reminders…';

  @override
  String get careNotHere => 'Your reminders aren’t on this device yet. They load once you’re connected.';

  @override
  String get careHowOften => 'How often?';

  @override
  String get careOnce => 'Once';

  @override
  String get careRepeats => 'Repeats';

  @override
  String get careByTime => 'Repeat by time (optional)';

  @override
  String careByDistance(String unit) {
    return 'Repeat by distance (optional) ($unit)';
  }

  @override
  String get carePeriod => 'Unit of time';

  @override
  String get careUnitDays => 'days';

  @override
  String get careUnitWeeks => 'weeks';

  @override
  String get careUnitMonths => 'months';

  @override
  String get careUnitYears => 'years';

  @override
  String get careRepeatHint => 'With both, whichever comes first counts.';

  @override
  String get careRepeatMissing => 'Say how often it repeats, by time or by distance.';

  @override
  String careWholeNumber(int least) {
    return 'Enter a whole number from $least to 999.';
  }

  @override
  String get careNextWhen => 'When is it next due?';

  @override
  String get careFromLast => 'From last time';

  @override
  String get careKnown => 'I know when';

  @override
  String get careLastDone => 'Last done';

  @override
  String get careLastMissing => 'Say when it was last done.';

  @override
  String careLastOdometer(String unit) {
    return 'Odometer then (optional) ($unit)';
  }

  @override
  String careFromVisit(String date) {
    return 'From your visit on $date';
  }

  @override
  String get careNext => 'Next due';

  @override
  String get careNextDate => 'Next due date (optional)';

  @override
  String careNextOdometer(String unit) {
    return 'Next due at odometer (optional) ($unit)';
  }

  @override
  String get careNextMissing => 'Add the next date or odometer reading.';

  @override
  String get careAwaits => 'The distance counts once you add the odometer reading from last time.';

  @override
  String careMoreAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more need attention',
      one: '1 more needs attention',
    );
    return '$_temp0';
  }

  @override
  String careAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count need attention',
      one: '1 needs attention',
    );
    return '$_temp0';
  }

  @override
  String get careOpens => 'Opens Care';

  @override
  String get careAwaitsTag => 'Needs last reading';

  @override
  String get careMore => 'More settings';

  @override
  String get careMoreHint => 'Counting and warnings';

  @override
  String get careWarnMoreHint => 'When to warn you';

  @override
  String get careBasis => 'Count the next one from';

  @override
  String get careBasisDone => 'When it’s done';

  @override
  String get careBasisDue => 'When it was due';

  @override
  String get careBasisHint => 'When it was due suits renewals such as insurance.';

  @override
  String get careWarnDays => 'Warn before the date (days)';

  @override
  String careWarnDistance(String unit) {
    return 'Warn before the distance ($unit)';
  }

  @override
  String careWarnHint(String ahead) {
    return 'Leave empty for automatic: $ahead before.';
  }

  @override
  String careDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count days', one: '1 day');
    return '$_temp0';
  }

  @override
  String careBoth(String first, String second) {
    return '$first and $second';
  }

  @override
  String get careWarning => 'Warning';

  @override
  String careAhead(String ahead) {
    return '$ahead before';
  }

  @override
  String careEvery(String interval) {
    return 'Every $interval';
  }

  @override
  String careEveryDay(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count days', one: 'day');
    return '$_temp0';
  }

  @override
  String careEveryWeek(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count weeks', one: 'week');
    return '$_temp0';
  }

  @override
  String careEveryMonth(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count months', one: 'month');
    return '$_temp0';
  }

  @override
  String careEveryYear(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count years', one: 'year');
    return '$_temp0';
  }

  @override
  String get careCounts => 'Counts from';

  @override
  String get carePause => 'Pause';

  @override
  String get carePauseHint => 'Stops warnings until you resume';

  @override
  String get carePaused => 'Paused';

  @override
  String get careResume => 'Resume';

  @override
  String careReadingOld(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Reading $count days old',
      one: 'Reading 1 day old',
    );
    return '$_temp0';
  }

  @override
  String careReadingOldNote(int count) {
    return 'The last reading is $count days old, so less distance may be left.';
  }

  @override
  String get careUpdateReading => 'Update odometer';

  @override
  String get careUpdateReadingHint => 'Shows how much distance is really left';

  @override
  String get careDeleteSchedule => 'Delete schedule';

  @override
  String get careDeleteScheduleAsk => 'Delete this schedule for good? Past visits stay in History.';

  @override
  String get careFromRecord => 'Schedule next time';

  @override
  String get careVisitNext => 'Schedule the next one';

  @override
  String get careVisitNextHint => 'Opens after you save this visit';

  @override
  String get careVisitLogged => 'Visit saved. Now choose when it’s due again.';

  @override
  String get careStaleAfter => 'Flag old odometer readings after (days)';

  @override
  String get careCompletes => 'Completes';

  @override
  String careThen(String when) {
    return 'Next due $when';
  }

  @override
  String get careCloses => 'Closes this reminder';

  @override
  String get careAwaitsHere => 'The distance counts once you add the odometer reading.';

  @override
  String get careTakenHint => 'Already completed by another entry';

  @override
  String careTaken(String title) {
    return '$title was already completed by another entry. This one didn’t move it again.';
  }

  @override
  String get careTakenTag => 'Reminder already completed';

  @override
  String get careVanished => 'The reminder it completed had been deleted.';

  @override
  String careCompleted(String titles) {
    return 'Completed $titles';
  }

  @override
  String careEarlier(String date, String titles) {
    return 'This was on $date. Saving it also completes $titles.';
  }

  @override
  String careEarlierMoves(String date, String title, String when) {
    return 'This was on $date. Saving it also moves $title to $when.';
  }

  @override
  String careCorrects(String titles) {
    return 'Saving this also changes when $titles is due next, unless you’ve moved it since.';
  }

  @override
  String get careConfirmSave => 'Confirm and save';

  @override
  String get careReopens => 'Any reminder it completed opens again unless you’ve changed its schedule since.';

  @override
  String get careLogWork => 'Log this work';

  @override
  String get careLogPayment => 'Log this payment';

  @override
  String get careAddReading => 'Add last reading';

  @override
  String get careAddReadingHint => 'Opens the entry that needs it';

  @override
  String get careProvisional => 'You can change this reminder once the entry before it has synced.';

  @override
  String get careKind => 'What is it?';

  @override
  String get careWork => 'Work';

  @override
  String get carePayment => 'Payment';

  @override
  String careUsualAmount(String currency) {
    return 'Usual amount (optional) ($currency)';
  }

  @override
  String get careUsual => 'Usual amount';

  @override
  String get careUsualHint => 'Fills in the expense form. Only a saved payment counts as spending.';

  @override
  String get careRenewals => 'Renewals keep their date, even when you pay early.';

  @override
  String careFromPayment(String date) {
    return 'From your payment on $date';
  }

  @override
  String careReopensNamed(String titles) {
    return 'Saving this opens $titles again, unless you’ve changed its schedule since.';
  }

  @override
  String get careDueDateHint => 'Leave it empty to keep it under Planned.';

  @override
  String get notifications => 'Notifications';

  @override
  String get notificationsHint => 'Count on Care, messages and odometer prompt';

  @override
  String get notifyInApp => 'In the app';

  @override
  String get notifyCount => 'Count on Care';

  @override
  String get notifyCountHint => 'How many things need attention. Snoozed and paused work is left out.';

  @override
  String get notifyNtfy => 'Messages with ntfy';

  @override
  String get notifySend => 'Send me messages';

  @override
  String notifySendHint(String server) {
    return 'One each time something becomes due soon, due or overdue. Titles, dates and vehicle names pass through $server.';
  }

  @override
  String get notifyNoNtfy => 'This installation doesn’t send messages now. Its administrator can turn ntfy on.';

  @override
  String get notifyServer => 'Server';

  @override
  String get notifyTopic => 'Topic';

  @override
  String get notifySubscribe =>
      'Subscribe to this topic in the ntfy app. Whoever knows it can read the messages, so keep it to yourself.';

  @override
  String get notifyCopy => 'Copy topic';

  @override
  String get notifyCopied => 'Topic copied.';

  @override
  String get notifyNotCopied => 'Couldn’t copy the topic. Select it and copy it yourself.';

  @override
  String get notifyNewTopic => 'New topic';

  @override
  String get notifyNewTopicAsk => 'Your phone gets no more messages until it subscribes to the new topic.';

  @override
  String get notifyNewTopicDone => 'Subscribe to the new topic in the ntfy app. The old one gets nothing more.';

  @override
  String notifyLanguage(String language, String zone) {
    return 'Messages are in $language and follow the time in $zone.';
  }

  @override
  String get notifyFailing =>
      'The last message may not have arrived. Care always shows what needs attention, and everything you logged is safe.';

  @override
  String get notifyNotHere => 'Can’t open your notification settings. Check your connection.';

  @override
  String get notifyWhich => 'Which ones count';

  @override
  String get notifyAll => 'All';

  @override
  String get notifyChosen => 'Only chosen';

  @override
  String get notifyOdometer => 'Odometer prompt';

  @override
  String get notifyOdometerEvery => 'Ask for a reading every (days)';

  @override
  String get notifyOff => 'Off';

  @override
  String get notifyOdometerHint =>
      'Asks in Care, and with ntfy if it’s on. Never about a vehicle whose odometer you noted in that time.';

  @override
  String get odometerNote => 'Note the odometer';

  @override
  String odometerLast(String date) {
    return 'Last reading $date';
  }

  @override
  String get exportHistory => 'Export or print';

  @override
  String get exportStats => 'Export';

  @override
  String get exportDates => 'Dates';

  @override
  String get exportNoFilters => 'None';

  @override
  String get exportCsv => 'Save as CSV';

  @override
  String get exportCsvHint => 'Every matching record, for a spreadsheet';

  @override
  String get exportPrint => 'Print';

  @override
  String get exportPrintHint => 'A simple page in a new tab';

  @override
  String get exportRecords => 'Save the records';

  @override
  String get exportRecordsHint => 'Every entry behind these results';

  @override
  String get exportResults => 'Save the results';

  @override
  String get exportResultsHint => 'Totals, rates and chart values';

  @override
  String get exportAsEntered =>
      'Amounts, readings and units stay as you entered them. Files are listed by name and are not included.';

  @override
  String get exportWorkedOut => 'The server works the results out again from every synced record.';

  @override
  String get exportWorking => 'Preparing…';

  @override
  String exportWaiting(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changes are still on this device. They are left out until they sync.',
      one: '1 change is still on this device. It is left out until it syncs.',
    );
    return '$_temp0';
  }

  @override
  String exportSaved(String name) {
    return 'Saved $name';
  }

  @override
  String get exportEmpty => 'No records match. Nothing was saved.';

  @override
  String get exportOffline => 'Can’t reach Odometrix. Connect, then try again. Nothing was saved.';
}
