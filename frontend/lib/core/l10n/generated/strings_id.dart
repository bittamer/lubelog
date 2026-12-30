// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'strings.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class StringsId extends Strings {
  StringsId([String locale = 'id']) : super(locale);

  @override
  String get calendarProgress => 'Progres kalender';

  @override
  String get home => 'Beranda';

  @override
  String get history => 'Riwayat';

  @override
  String get care => 'Perawatan';

  @override
  String get stats => 'Statistik';

  @override
  String get add => 'Tambah';

  @override
  String get settings => 'Pengaturan';

  @override
  String get close => 'Tutup';

  @override
  String get allVehicles => 'Semua kendaraan';

  @override
  String get noVehicles => 'Belum ada kendaraan';

  @override
  String get homeEmpty => 'Nama, jenis, dan tenaga penggerak sudah cukup untuk mulai. Sisanya bisa menyusul.';

  @override
  String get historyEmptyTitle => 'Belum ada catatan';

  @override
  String get historyEmpty =>
      'Catatan tampil di sini per bulan, baik Anda mencatat setiap pengisian maupun hanya dua servis setahun.';

  @override
  String get careEmptyTitle => 'Belum ada jadwal';

  @override
  String get careEmpty => 'Servis, pajak, dan tenggat lain tampil di sini setelah Anda menambahkan pengingat.';

  @override
  String get statsEmptyTitle => 'Belum ada grafik';

  @override
  String get statsEmpty =>
      'Tren terbentuk dari catatan yang Anda simpan. Angka yang tidak dicatat dibiarkan kosong, bukan dihitung nol.';

  @override
  String get addTitle => 'Tambah catatan';

  @override
  String get fuel => 'Bahan bakar';

  @override
  String get fuelHint => 'Pengisian penuh atau sebagian';

  @override
  String get charging => 'Pengisian daya';

  @override
  String get chargingHint => 'Di rumah atau tempat umum';

  @override
  String get maintenance => 'Perawatan';

  @override
  String get maintenanceHint => 'Servis, perbaikan, atau peningkatan';

  @override
  String get expense => 'Pengeluaran';

  @override
  String get expenseAmount => 'Jumlah';

  @override
  String get expenseCategory => 'Kategori';

  @override
  String get expenseLabel => 'Label khusus (opsional)';

  @override
  String get expenseFrequent => 'Sering dipilih';

  @override
  String get expenseParking => 'Parkir';

  @override
  String get expenseInsurance => 'Asuransi';

  @override
  String get expenseRegistrationTax => 'Registrasi dan pajak';

  @override
  String get expenseTolls => 'Tol';

  @override
  String get expenseWashing => 'Cuci dan salon kendaraan';

  @override
  String get expenseAccessories => 'Aksesori';

  @override
  String get expenseFines => 'Denda';

  @override
  String get expenseOther => 'Lainnya';

  @override
  String get saveExpense => 'Simpan pengeluaran';

  @override
  String get expenseReading => 'Odometer (opsional)';

  @override
  String get expenseAmountInvalid => 'Masukkan jumlah hingga 14 digit sebelum koma dan 3 digit setelah koma.';

  @override
  String get expenseLabelInvalid => 'Gunakan maksimal 80 karakter.';

  @override
  String get expenseNoteInvalid => 'Gunakan maksimal 5.000 karakter.';

  @override
  String get expenseFailed => 'Pengeluaran belum tersimpan. Kosongkan ruang atau hapus berkas, lalu coba lagi.';

  @override
  String get expenseCurrencyChanged =>
      'Mata uang garasi berubah. Pembayaran tetap tersimpan di perangkat ini dalam mata uang aslinya.';

  @override
  String get expenseHint => 'Asuransi, pajak, parkir, atau tol';

  @override
  String get odometer => 'Odometer';

  @override
  String get odometerHint => 'Hanya angka odometer';

  @override
  String get note => 'Catatan';

  @override
  String get noteHint => 'Apa pun yang perlu diingat';

  @override
  String get observationText => 'Pengamatan';

  @override
  String get saveNote => 'Simpan catatan';

  @override
  String get noteMissing => 'Tulis pengamatan.';

  @override
  String get noteLength => 'Batasi pengamatan hingga 5000 karakter dan setiap tag hingga 100 karakter.';

  @override
  String get relatedOptional => 'Catatan terkait (opsional)';

  @override
  String get noLink => 'Tanpa tautan';

  @override
  String get relatedRecord => 'Catatan terkait';

  @override
  String get chooseVehicle => 'Pilih kendaraan';

  @override
  String get signedInAs => 'Masuk sebagai';

  @override
  String get username => 'Nama pengguna';

  @override
  String get role => 'Peran';

  @override
  String get roleAdministrator => 'Administrator instalasi';

  @override
  String get roleOwner => 'Pemilik';

  @override
  String get displayAndUnits => 'Tampilan dan satuan';

  @override
  String get appearance => 'Tema';

  @override
  String get appearanceSystem => 'Sistem';

  @override
  String get appearanceLight => 'Terang';

  @override
  String get appearanceDark => 'Gelap';

  @override
  String get language => 'Bahasa';

  @override
  String get distance => 'Jarak';

  @override
  String get volume => 'Volume';

  @override
  String get gallonUs => 'gal (AS)';

  @override
  String get fuelEfficiency => 'Efisiensi BBM';

  @override
  String get chargingEfficiency => 'Efisiensi daya';

  @override
  String get spending => 'Pengeluaran';

  @override
  String get exampleNote => 'Angka contoh. Browser ini menyimpan pilihan ini untuk akun Anda.';

  @override
  String get administration => 'Administrasi';

  @override
  String get administrationHint => 'Pengguna, pengaturan instalasi, dan kondisi sistem';

  @override
  String get about => 'Tentang Odometrix';

  @override
  String get aboutHint => 'Versi, asal-usul, dan lisensi';

  @override
  String version(String number) {
    return 'Versi $number';
  }

  @override
  String get origins => 'Asal-usul';

  @override
  String get originsText =>
      'Odometrix adalah penulisan ulang independen dari LubeLogger, yang awalnya dikembangkan oleh Hargata Softworks.';

  @override
  String get lubeLoggerLink => 'LubeLogger di GitHub';

  @override
  String get license => 'Lisensi';

  @override
  String get licenseText => 'Odometrix dan LubeLogger tersedia di bawah Lisensi MIT.';

  @override
  String get typeface => 'Huruf';

  @override
  String get typefaceText => 'Barlow, karya The Barlow Project Authors, di bawah SIL Open Font License 1.1.';

  @override
  String get signOut => 'Keluar';

  @override
  String get signingOut => 'Sedang keluar…';

  @override
  String get signOutFailed => 'Odometrix tidak dapat dihubungi, jadi Anda masih masuk. Coba lagi saat tersambung.';

  @override
  String get cantConnect => 'Odometrix tidak dapat dihubungi. Periksa koneksi Anda.';

  @override
  String get tryAgain => 'Coba lagi';

  @override
  String get connecting => 'Menghubungkan…';

  @override
  String get signIn => 'Masuk';

  @override
  String get signingIn => 'Sedang masuk…';

  @override
  String get password => 'Kata sandi';

  @override
  String get show => 'Lihat';

  @override
  String get hide => 'Tutup';

  @override
  String get showPassword => 'Lihat kata sandi';

  @override
  String get hidePassword => 'Tutup kata sandi';

  @override
  String get signInIncomplete => 'Isi nama pengguna dan kata sandi.';

  @override
  String get signInWrong => 'Nama pengguna dan kata sandi tidak cocok. Periksa keduanya, lalu coba lagi.';

  @override
  String get signInUnreachable => 'Odometrix tidak dapat dihubungi. Periksa koneksi Anda, lalu coba lagi.';

  @override
  String get signInFailed => 'Odometrix gagal memproses. Coba lagi.';

  @override
  String get sessionEnded => 'Sesi Anda berakhir. Masuk lagi untuk melanjutkan.';

  @override
  String get passwordOff => 'Masuk dengan kata sandi dinonaktifkan di instalasi ini.';

  @override
  String signInWith(String provider) {
    return 'Masuk dengan $provider';
  }

  @override
  String openingProvider(String provider) {
    return 'Membuka $provider…';
  }

  @override
  String get orPassword => 'atau gunakan kata sandi';

  @override
  String providerHelp(String provider) {
    return '$provider memastikan identitas Anda, lalu membawa Anda kembali ke sini.';
  }

  @override
  String providerCancelled(String provider) {
    return 'Anda membatalkan masuk dengan $provider. Tidak ada yang berubah.';
  }

  @override
  String providerRefused(String provider) {
    return 'Akun $provider Anda tidak diizinkan masuk ke sini. Jika diminta membagikan grup Anda, coba lagi dan izinkan. Jika tidak, tanyakan kepada pengelola Odometrix.';
  }

  @override
  String get accountDisabled => 'Akun ini dinonaktifkan. Tanyakan kepada pengelola Odometrix.';

  @override
  String get registrationClosed => 'Akun baru ditutup di sini. Minta pengelola Odometrix menambahkan Anda.';

  @override
  String providerDown(String provider) {
    return '$provider sedang tidak dapat dihubungi. Coba lagi beberapa menit lagi.';
  }

  @override
  String get signInExpired => 'Proses masuk itu sudah kedaluwarsa atau sudah dipakai. Coba lagi.';

  @override
  String providerUnverified(String provider) {
    return 'Odometrix tidak dapat memverifikasi jawaban dari $provider. Coba lagi.';
  }

  @override
  String get signedOut => 'Anda sudah keluar.';

  @override
  String providerStillSignedIn(String provider) {
    return 'Anda sudah keluar di sini. $provider tidak merespons, jadi Anda masih masuk di sana.';
  }

  @override
  String signOutProvider(String provider) {
    return 'Keluar dari $provider juga';
  }

  @override
  String signOutProviderHelp(String provider) {
    return 'Di perangkat bersama, keluar juga dari $provider. Jika tidak, orang berikutnya dapat membuka akun Anda tanpa masuk.';
  }

  @override
  String get vehicles => 'Kendaraan';

  @override
  String get addVehicle => 'Tambah kendaraan';

  @override
  String get manageVehicles => 'Kelola kendaraan';

  @override
  String get noActiveVehicles => 'Tidak ada kendaraan aktif';

  @override
  String get noActiveVehiclesHelp => 'Pulihkan kendaraan yang diarsipkan atau tambahkan yang baru.';

  @override
  String get openingVehicles => 'Membuka kendaraan Anda…';

  @override
  String get vehiclesUnreachable => 'Kendaraan Anda tidak dapat dibuka. Periksa koneksi Anda.';

  @override
  String get vehicleGone => 'Kendaraan ini tidak ada di garasi Anda.';

  @override
  String get addNeedsVehicle => 'Setiap catatan terkait dengan kendaraan, jadi tambahkan kendaraan dulu.';

  @override
  String get changeVehicle => 'Ganti kendaraan';

  @override
  String get car => 'Mobil';

  @override
  String get motorcycle => 'Sepeda motor';

  @override
  String get combustion => 'Bensin/diesel';

  @override
  String get hybrid => 'Hybrid';

  @override
  String get plugInHybrid => 'Plug-in hybrid';

  @override
  String get batteryElectric => 'Listrik baterai';

  @override
  String get noOdometer => 'Belum ada angka odometer';

  @override
  String get recentActivity => 'Aktivitas terbaru';

  @override
  String get homeMetrics => 'Metrik beranda';

  @override
  String recordedRate(String unit) {
    return 'Biaya tercatat/$unit';
  }

  @override
  String get homeReading => 'Tambahkan angka odometer terbaru untuk mengukur jarak bulan ini.';

  @override
  String get homePending => 'Termasuk perubahan yang menunggu sinkronisasi.';

  @override
  String get monthlySpend => 'Pengeluaran bulanan';

  @override
  String get vehicleEmptyTitle => 'Belum ada catatan';

  @override
  String get vehicleEmpty =>
      'Catatan pertama memulai riwayat kendaraan ini. Pengisian tanpa angka odometer juga dihitung.';

  @override
  String get vehicleProfile => 'Profil kendaraan';

  @override
  String get vehicleProfileHint => 'Detail, kepemilikan, dan arsip';

  @override
  String get yourGarage => 'Garasi Anda';

  @override
  String get currency => 'Mata uang';

  @override
  String get yourRole => 'Peran Anda';

  @override
  String get roleMember => 'Anggota';

  @override
  String get roleViewer => 'Pengamat';

  @override
  String get opening => 'Membuka…';

  @override
  String get garageUnreachable => 'Garasi Anda tidak dapat dibuka. Periksa koneksi Anda.';

  @override
  String get newVehicle => 'Kendaraan baru';

  @override
  String get editRecord => 'Edit catatan';

  @override
  String get removeRecord => 'Hapus catatan';

  @override
  String get removeRecordAsk => 'Hapus catatan ini beserta berkasnya? Tindakan ini tidak dapat dibatalkan.';

  @override
  String get recordChanged => 'Catatan berubah. Tinjau sebelum menghapus.';

  @override
  String get editOrphan => 'Catatan asli tidak tersedia lagi. Ini edit Anda dan tidak dihitung dalam total.';

  @override
  String get recordStale =>
      'Catatan ini berubah. Edit Anda disimpan untuk ditinjau. Tutup untuk melihat catatan terbaru.';

  @override
  String get recordOnline => 'Perubahan belum dapat dikonfirmasi. Periksa koneksi dan coba lagi.';

  @override
  String get recordRefused => 'Anda tidak dapat mengubah catatan ini.';

  @override
  String get recordSending =>
      'Sinkronkan catatan ini sebelum mengubahnya. Unggahan sebelumnya mungkin sudah diterima server.';

  @override
  String get reviewEdit => 'Tinjau edit saya';

  @override
  String get forgetEdit => 'Buang edit saya';

  @override
  String get reviewNotice => 'Ini perubahan Anda sebelumnya. Jika disimpan, versi yang baru Anda tinjau akan diganti.';

  @override
  String get recordInvalid => 'Periksa catatan dan mata uang garasi sebelum menyimpan.';

  @override
  String get recordFilesWaiting => 'Sinkronkan atau hapus berkas tertunda sebelum menghapus catatan ini.';

  @override
  String get editVehicle => 'Ubah kendaraan';

  @override
  String get name => 'Nama';

  @override
  String get nameMissing => 'Isi nama.';

  @override
  String get vehicleClass => 'Jenis';

  @override
  String get classMissing => 'Pilih jenis.';

  @override
  String get powertrain => 'Tenaga penggerak';

  @override
  String get powertrainMissing => 'Pilih tenaga penggerak.';

  @override
  String get photo => 'Foto';

  @override
  String photoHint(int limit) {
    return 'JPEG, PNG, atau WebP, maksimal $limit MB. Data lokasi dihapus.';
  }

  @override
  String get addPhoto => 'Tambah foto';

  @override
  String get replacePhoto => 'Ganti foto';

  @override
  String get removePhoto => 'Hapus foto';

  @override
  String photoTooLarge(int limit) {
    return 'Foto itu terlalu besar. Pilih yang maksimal $limit MB dan 64 megapiksel.';
  }

  @override
  String get photoInvalid => 'Berkas itu tidak bisa dipakai. Pilih foto JPEG, PNG, atau WebP.';

  @override
  String get specifications => 'Spesifikasi';

  @override
  String get specificationsHint => 'Merek, model, pelat, dan kapasitas';

  @override
  String get ownership => 'Kepemilikan';

  @override
  String get ownershipHint => 'Detail pembelian dan penjualan';

  @override
  String get notes => 'Catatan';

  @override
  String get make => 'Merek';

  @override
  String get model => 'Model';

  @override
  String get year => 'Tahun';

  @override
  String get licensePlate => 'Pelat nomor';

  @override
  String get vin => 'VIN atau nomor rangka';

  @override
  String get fuelTank => 'Tangki BBM';

  @override
  String get batteryCapacity => 'Kapasitas baterai';

  @override
  String get purchaseDate => 'Tanggal beli';

  @override
  String get purchasePrice => 'Harga beli';

  @override
  String get purchaseOdometer => 'Odometer saat beli';

  @override
  String get saleDate => 'Tanggal jual';

  @override
  String get salePrice => 'Harga jual';

  @override
  String get saleOdometer => 'Odometer saat jual';

  @override
  String get notSet => 'Belum diisi';

  @override
  String clear(String field) {
    return 'Kosongkan $field';
  }

  @override
  String inUnit(String field, String unit) {
    return '$field ($unit)';
  }

  @override
  String numberInvalid(String example) {
    return 'Isi angka, misalnya $example.';
  }

  @override
  String get yearInvalid => 'Isi tahun antara 1885 dan 2100.';

  @override
  String get saleBeforePurchase => 'Tanggal jual tidak boleh sebelum tanggal beli.';

  @override
  String get valueRefused => 'Periksa isian ini.';

  @override
  String get saveVehicle => 'Simpan kendaraan';

  @override
  String get saveChanges => 'Simpan perubahan';

  @override
  String get saving => 'Menyimpan…';

  @override
  String get checkFields => 'Beberapa isian perlu diperiksa.';

  @override
  String get saveUnreachable =>
      'Penyimpanan belum bisa dipastikan. Isian Anda masih ada, dan mencoba lagi tidak menambah kendaraan kedua.';

  @override
  String get saveFailed => 'Odometrix gagal menyimpan. Isian Anda masih ada. Coba lagi.';

  @override
  String get photoNotSaved => 'Kendaraan tersimpan, tetapi fotonya belum.';

  @override
  String get repeatRecord => 'Ulangi';

  @override
  String get discardCapture => 'Hapus draf ini beserta berkasnya?';

  @override
  String get draftFailed => 'Draf belum tersimpan. Periksa penyimpanan perangkat sebelum keluar.';

  @override
  String get draftExists => 'Selesaikan dahulu draf untuk kendaraan ini.';

  @override
  String get draftRestored => 'Ini perubahan Anda sebelumnya yang belum disimpan.';

  @override
  String get startOver => 'Mulai dari awal';

  @override
  String get edit => 'Ubah';

  @override
  String get archiveVehicle => 'Arsipkan kendaraan';

  @override
  String get archiveHint => 'Disembunyikan dari Beranda, pilihan kendaraan, dan Tambah. Riwayatnya tetap ada.';

  @override
  String get restoreVehicle => 'Pulihkan kendaraan';

  @override
  String get archived => 'Diarsipkan';

  @override
  String archivedOn(String date) {
    return 'Diarsipkan pada $date. Riwayatnya tetap ada, dan catatan baru bisa ditambahkan setelah dipulihkan.';
  }

  @override
  String get changeFailed => 'Odometrix tidak dapat dihubungi, jadi tidak ada yang berubah. Coba lagi.';

  @override
  String get permanentDeletion => 'Penghapusan permanen';

  @override
  String get permanentDeletionHelp =>
      'Menghapus kendaraan ini beserta seluruh isinya. Arsipkan saja jika riwayatnya ingin disimpan.';

  @override
  String activeCount(int count) {
    return '$count aktif';
  }

  @override
  String archivedCount(int count) {
    return '$count diarsipkan';
  }

  @override
  String get sharedDeviceChoice => 'Ini perangkat bersama';

  @override
  String get sharedDeviceHint => 'Lebih cepat keluar saat tidak digunakan.';

  @override
  String get recoverTitle => 'Pulihkan akses';

  @override
  String get recoverHelp =>
      'Tautan ini memasukkan Anda sekali sebagai administrator. Tautan habis dipakai saat Anda melanjutkan, dan sesinya berakhir lebih cepat dari biasanya.';

  @override
  String get recoverUse => 'Gunakan tautan pemulihan';

  @override
  String get recoverUsing => 'Membuka Odometrix…';

  @override
  String get recoverInvalid =>
      'Tautan pemulihan ini kedaluwarsa atau sudah dipakai. Minta yang baru kepada pengelola Odometrix.';

  @override
  String get goToSignIn => 'Ke halaman masuk';

  @override
  String get sessions => 'Sesi dan keamanan';

  @override
  String get sessionsHint => 'Perangkat yang masuk dan kata sandi Anda';

  @override
  String get signedInDevices => 'Perangkat yang masuk';

  @override
  String get openingSessions => 'Membuka daftar perangkat…';

  @override
  String get sessionsUnreachable => 'Daftar perangkat tidak dapat dibuka. Periksa koneksi Anda.';

  @override
  String get thisDevice => 'Perangkat ini';

  @override
  String get sharedDevice => 'Perangkat bersama';

  @override
  String get unknownDevice => 'Perangkat tidak dikenal';

  @override
  String browserOn(String browser, String system) {
    return '$browser di $system';
  }

  @override
  String get recoveryLink => 'Tautan pemulihan';

  @override
  String get activeNow => 'Sedang aktif';

  @override
  String lastSeen(String when) {
    return 'Terakhir aktif $when';
  }

  @override
  String get endSession => 'Keluarkan';

  @override
  String endSessionOf(String device) {
    return 'Keluarkan $device';
  }

  @override
  String sessionEndedThere(String device) {
    return '$device sudah dikeluarkan.';
  }

  @override
  String get endOtherSessions => 'Keluarkan perangkat lain';

  @override
  String get otherSessionsEnded => 'Perangkat lain sudah dikeluarkan.';

  @override
  String get onlyThisDevice => 'Anda hanya masuk di perangkat ini.';

  @override
  String get changePassword => 'Ganti kata sandi';

  @override
  String get newPassword => 'Kata sandi baru';

  @override
  String get newPasswordHint => 'Minimal 12 karakter. Hindari nama Anda dan kata sandi umum.';

  @override
  String get newPasswordRefused => 'Pilih kata sandi yang lebih panjang dan tidak umum.';

  @override
  String get alsoEndOthers => 'Keluarkan juga perangkat lain';

  @override
  String get passwordChanged => 'Kata sandi Anda sudah diganti.';

  @override
  String get confirmTitle => 'Pastikan ini Anda';

  @override
  String get confirmPasswordHelp => 'Masukkan lagi kata sandi untuk melanjutkan. Belum ada yang berubah.';

  @override
  String get confirmContinue => 'Lanjutkan';

  @override
  String get confirming => 'Mengonfirmasi…';

  @override
  String get confirmWrong => 'Kata sandi salah. Coba lagi.';

  @override
  String confirmWith(String provider) {
    return 'Konfirmasi dengan $provider';
  }

  @override
  String confirmWithHelp(String provider) {
    return '$provider meminta Anda masuk lagi, lalu membawa Anda kembali ke sini.';
  }

  @override
  String get confirmImpossible =>
      'Sesi ini tidak bisa dikonfirmasi lagi. Minta tautan pemulihan baru kepada pengelola Odometrix.';

  @override
  String get cancel => 'Batal';

  @override
  String get confirmed => 'Identitas Anda sudah dikonfirmasi. Pilih lagi tindakan yang Anda inginkan.';

  @override
  String get confirmCancelled => 'Anda tidak mengonfirmasi, jadi tidak ada yang berubah.';

  @override
  String confirmDifferent(String provider) {
    return 'Itu akun $provider yang berbeda. Anda masih masuk di sini, dan tidak ada yang berubah.';
  }

  @override
  String get deletePermanently => 'Hapus permanen';

  @override
  String deleteTitle(String name) {
    return 'Hapus $name?';
  }

  @override
  String deleteWarning(String name) {
    return '$name beserta catatan, dokumen, dan fotonya dihapus selamanya. Tindakan ini tidak bisa dibatalkan.';
  }

  @override
  String deleteVehicle(String name) {
    return 'Hapus $name selamanya';
  }

  @override
  String get deleting => 'Menghapus…';

  @override
  String keepVehicle(String name) {
    return 'Simpan $name';
  }

  @override
  String deleteUnconfirmed(String name) {
    return 'Belum pasti $name sudah dihapus. Periksa koneksi Anda dan coba lagi.';
  }

  @override
  String get odometerReading => 'Angka odometer';

  @override
  String get reading => 'Angka';

  @override
  String get readingMissing => 'Isi angka pada odometer.';

  @override
  String readingTooLarge(String largest) {
    return 'Isi paling banyak $largest.';
  }

  @override
  String get dateAndTime => 'Tanggal dan waktu';

  @override
  String get inFuture => 'Pilih waktu yang sudah lewat.';

  @override
  String get noteOptional => 'Catatan (opsional)';

  @override
  String get saveReading => 'Simpan angka';

  @override
  String get meterQuestion => 'Odometer diganti atau kembali ke nol?';

  @override
  String get meterSame => 'Tidak';

  @override
  String get meterReplaced => 'Diganti';

  @override
  String get meterRolledOver => 'Ke nol';

  @override
  String get readingNew => 'Angka pada odometer baru';

  @override
  String oldEnd(String unit) {
    return 'Angka terakhir odometer lama ($unit)';
  }

  @override
  String get oldEndHelp => 'Kosongkan jika tidak tercatat. Jarak sampai penggantian tetap tidak diketahui.';

  @override
  String rollsOverAt(String unit) {
    return 'Kembali ke nol pada ($unit)';
  }

  @override
  String get rollsOverHelp => 'Satu lebih besar dari angka tertinggi yang bisa ditampilkan.';

  @override
  String get rollsOverMissing => 'Isi angka saat odometer mulai lagi dari nol.';

  @override
  String get rollsOverLow => 'Isi angka yang lebih tinggi dari angka odometer.';

  @override
  String readingBelow(String reading, String moment) {
    return 'Lebih rendah dari $reading pada $moment. Periksa angka dan tanggalnya, atau pilih di bawah jika odometer diganti atau kembali ke nol.';
  }

  @override
  String readingAbove(String reading, String moment) {
    return 'Lebih tinggi dari $reading pada $moment. Periksa angka dan tanggalnya.';
  }

  @override
  String changeBelow(String reading, String moment) {
    return 'Odometer sudah menunjukkan $reading pada $moment. Periksa angka dan tanggalnya.';
  }

  @override
  String get saveAnyway => 'Tetap simpan';

  @override
  String get vehicleDistance => 'Jarak kendaraan';

  @override
  String atLeast(String distance) {
    return 'Minimal $distance';
  }

  @override
  String get distanceUnknown => 'Sebagian jarak tidak diketahui. Riwayat menunjukkan letaknya.';

  @override
  String distanceThen(String distance) {
    return 'Jarak kendaraan $distance';
  }

  @override
  String distanceThenAtLeast(String distance) {
    return 'Jarak kendaraan minimal $distance';
  }

  @override
  String replacedAt(String reading) {
    return 'Odometer diganti. Yang lama berakhir di $reading.';
  }

  @override
  String get replaced => 'Odometer diganti.';

  @override
  String rolledOverAt(String reading) {
    return 'Kembali ke nol pada $reading.';
  }

  @override
  String get problemOutOfLine => 'Tidak cocok dengan angka di sekitarnya, jadi tidak dihitung.';

  @override
  String get problemDrop => 'Lebih rendah dari angka sebelumnya. Jarak di antaranya tidak diketahui.';

  @override
  String get problemChange => 'Odometer sudah menunjukkan angka yang lebih tinggi. Jarak di antaranya tidak diketahui.';

  @override
  String get problemEnd => 'Angka terakhir odometer lama tidak ada, jadi jarak sampai di sini tidak diketahui.';

  @override
  String get vehicleMissing => 'Pilih kendaraan.';

  @override
  String get notSavedHere =>
      'Belum tersimpan. Perangkat ini tidak dapat menyimpan angka odometer. Isian Anda masih ada di sini. Kosongkan sebagian ruang, lalu coba lagi.';

  @override
  String get storageUnavailable =>
      'Browser ini tidak dapat menyimpan catatan dengan aman, jadi tidak ada yang bisa disimpan di sini. Kosongkan sebagian ruang, perbarui browser, atau keluar dari mode privat, lalu coba lagi.';

  @override
  String get undoSave => 'Urungkan';

  @override
  String get entryRemoved => 'Catatan dihapus';

  @override
  String get undoUnconfirmed => 'Penghapusan belum dapat dikonfirmasi. Periksa Riwayat setelah sinkronisasi.';

  @override
  String get savedHere => 'Tersimpan di perangkat ini';

  @override
  String get saved => 'Tersimpan';

  @override
  String get pending => 'Tertunda';

  @override
  String get notAccepted => 'Tidak diterima';

  @override
  String get refusedArchived => 'Kendaraan ini diarsipkan. Pulihkan, lalu sinkronkan lagi.';

  @override
  String get refusedAccess => 'Anda tidak lagi dapat menambah catatan di garasi ini.';

  @override
  String get refusedConflict => 'Server sudah punya catatan lain dengan ID yang sama.';

  @override
  String get refusedOther => 'Server tidak menerima catatan ini. Catatan masih ada di perangkat ini.';

  @override
  String get historyUnreadable => 'Catatan di perangkat ini tidak dapat dibuka.';

  @override
  String get historyUnreachable => 'Odometrix tidak dapat dihubungi, jadi catatan sebelumnya belum ada di sini.';

  @override
  String get openingRecords => 'Membuka catatan Anda…';

  @override
  String get syncStorageTitle => 'Sinkronisasi dan penyimpanan';

  @override
  String get pendingRecords => 'Catatan belum tersinkron';

  @override
  String get pendingFiles => 'Berkas belum tersinkron';

  @override
  String get pendingDrafts => 'Draf dan perubahan';

  @override
  String get cachedFiles => 'Salinan berkas';

  @override
  String get clearCopies => 'Hapus data tembolok';

  @override
  String get clearHelp =>
      'Sinkronkan lagi untuk memulihkan riwayat luring. Draf, perubahan, catatan dan berkas yang belum terkirim tetap di sini.';

  @override
  String get clearDone => 'Data tembolok dihapus. Sinkronkan untuk memperbarui riwayat.';

  @override
  String get clearFailed => 'Sebagian salinan gagal dihapus. Data yang belum terkirim tetap aman. Coba lagi.';

  @override
  String get cleanupFailed =>
      'Anda sudah keluar, tetapi sebagian data mungkin masih ada di perangkat ini. Masuk dengan akun yang sama untuk memeriksanya.';

  @override
  String get pendingWarning =>
      'Sebagian data hanya ada di perangkat ini. Sinkronisasi mengirim catatan dan berkas tersimpan. Periksa draf dan usulan perubahan Anda.';

  @override
  String get syncSignOut => 'Sinkronkan dan keluar';

  @override
  String get exportPending => 'Ekspor data yang belum terkirim';

  @override
  String get exportCheck =>
      'Periksa unduhan JSON pribadi Anda sebelum membuang data. Aplikasi ini tidak dapat mengimpornya.';

  @override
  String get exportFailed => 'Server tidak dapat membuat berkas ini. Tidak ada yang disimpan. Coba lagi nanti.';

  @override
  String get discardSignOut => 'Buang dan keluar';

  @override
  String get discardWarning =>
      'Hapus permanen draf, perubahan, dan salinan yang belum terkirim di perangkat ini? Data yang sudah terkirim tetap di server.';

  @override
  String get confirmDiscardSignOut => 'Hapus data lokal dan keluar';

  @override
  String get sync => 'Sinkronisasi';

  @override
  String get syncStatus => 'Status';

  @override
  String get syncOffline => 'Odometrix tidak dapat dihubungi';

  @override
  String get syncStorage => 'Penyimpanan perangkat ini gagal';

  @override
  String get syncVersion => 'Versi lain sedang terbuka';

  @override
  String get syncLabelVersion => 'Sinkronisasi: versi lain sedang terbuka';

  @override
  String get otherVersion =>
      'Versi lain Odometrix sedang membuka atau terakhir mengubah catatan di perangkat ini. Tutup jendela lainnya, lalu buka kembali saat daring. Tidak ada yang dihapus.';

  @override
  String get notSavedVersion =>
      'Belum disimpan. Versi lain Odometrix sedang membuka atau terakhir mengubah catatan di perangkat ini. Tutup jendela lainnya, lalu buka kembali saat daring.';

  @override
  String get unreadableEntry => 'Catatan dari versi lain';

  @override
  String get unreadableHelp =>
      'Versi Odometrix ini tidak dapat membacanya, jadi catatan ini belum dikirim. Catatan tetap di perangkat ini dan terkirim sendiri setelah versi yang mengenalinya dibuka. Ekspor menyimpan salinan beserta berkasnya.';

  @override
  String get syncDone => 'Semua sudah sinkron';

  @override
  String get syncWaiting => 'Belum sinkron';

  @override
  String get syncing => 'Menyinkronkan…';

  @override
  String get syncCount => 'Menunggu sinkronisasi';

  @override
  String get syncRefusedCount => 'Tidak diterima';

  @override
  String get syncLast => 'Terakhir sinkron';

  @override
  String get never => 'Belum pernah';

  @override
  String get syncNow => 'Sinkronkan sekarang';

  @override
  String get syncSafe => 'Yang menunggu aman di perangkat ini dan terkirim sendiri setelah koneksi kembali.';

  @override
  String get syncRefusedHelp => 'Catatan atau berkasnya menunjukkan alasan tidak diterima.';

  @override
  String syncLabel(int count) {
    return 'Sinkronisasi: $count menunggu';
  }

  @override
  String syncLabelRefused(int count) {
    return 'Sinkronisasi: $count tidak diterima';
  }

  @override
  String get syncLabelStorage => 'Sinkronisasi: penyimpanan perangkat ini gagal';

  @override
  String get syncLabelOffline => 'Sinkronisasi: Odometrix tidak dapat dihubungi';

  @override
  String get copyLocked =>
      'Perangkat ini terlalu lama tidak menghubungi Odometrix, jadi salinan garasi Anda dikunci. Sambungkan untuk membukanya. Catatan yang belum sinkron tetap disimpan.';

  @override
  String get vehiclesNotHere =>
      'Kendaraan Anda belum ada di perangkat ini. Sambungkan ke Odometrix sekali, dan setelah itu bisa dibuka tanpa koneksi.';

  @override
  String get partial => 'Sebagian';

  @override
  String recordsAway(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count catatan belum ada di perangkat ini',
    );
    return '$_temp0';
  }

  @override
  String recordCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count catatan');
    return '$_temp0';
  }

  @override
  String counted(String when) {
    return 'Dihitung $when.';
  }

  @override
  String get archivedOnDemand => 'Kendaraan yang diarsipkan dimuat saat diminta.';

  @override
  String get archivedUncounted =>
      'Catatan kendaraan yang diarsipkan tidak ada di perangkat ini, jadi beberapa bulan mungkin hanya sebagian.';

  @override
  String archivedLoadFailed(String name) {
    return 'Odometrix tidak dapat dihubungi. Catatan $name dimuat setelah Anda tersambung.';
  }

  @override
  String get recordsNotHere => 'Catatan ini belum ada di perangkat ini. Sambungkan ke Odometrix untuk memuatnya.';

  @override
  String get loading => 'Memuat…';

  @override
  String get storageKept => 'Dilindungi';

  @override
  String get storageEvictable => 'Dapat dihapus browser';

  @override
  String get storage => 'Penyimpanan';

  @override
  String get syncCopy => 'Sampai Odometrix menjawab, Anda melihat salinan perangkat ini dari sinkronisasi terakhir.';

  @override
  String get files => 'Nota dan dokumen';

  @override
  String get filesOptional => 'Nota dan dokumen (opsional)';

  @override
  String filesHint(int limit) {
    return 'Foto dan PDF, masing-masing hingga $limit MB. Data lokasi dihapus dari foto.';
  }

  @override
  String get takePhoto => 'Ambil foto';

  @override
  String get chooseFiles => 'Pilih berkas';

  @override
  String get photoFile => 'Foto';

  @override
  String fileNotUsable(String name) {
    return '“$name” bukan foto atau PDF.';
  }

  @override
  String fileTooLarge(String name, int limit) {
    return '“$name” lebih besar dari $limit MB.';
  }

  @override
  String get filesUnreadable => 'Berkas itu tidak dapat dibaca. Pilih lagi.';

  @override
  String openFile(String name) {
    return 'Buka $name';
  }

  @override
  String removeFile(String name) {
    return 'Hapus $name';
  }

  @override
  String removeFileAsk(String name) {
    return 'Hapus “$name” secara permanen?';
  }

  @override
  String get remove => 'Hapus';

  @override
  String get removing => 'Menghapus…';

  @override
  String get keep => 'Pertahankan';

  @override
  String get removeFileFailed => 'Odometrix tidak dapat dihubungi, jadi berkas ini belum dihapus. Coba lagi.';

  @override
  String get removeFileRefused => 'Anda tidak dapat menghapus berkas di garasi ini.';

  @override
  String fileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count berkas');
    return '$_temp0';
  }

  @override
  String get documents => 'Dokumen';

  @override
  String get documentsHint => 'STNK, asuransi, dan surat lain kendaraan ini.';

  @override
  String get notStored => 'Belum tersimpan';

  @override
  String filesNotStored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Perangkat ini tidak dapat menyimpan $count berkas. Kosongkan sebagian ruang, lalu coba lagi.',
    );
    return '$_temp0';
  }

  @override
  String get notSavedWithFiles =>
      'Belum tersimpan. Perangkat ini tidak dapat menyimpan angka odometer dan berkasnya. Isian Anda masih ada di sini. Kosongkan sebagian ruang atau hapus satu berkas, lalu coba lagi.';

  @override
  String get fileRefused => 'Server tidak menerima berkas ini. Berkasnya masih ada di perangkat ini.';

  @override
  String get fileRefusedAccess => 'Anda tidak lagi dapat menambah berkas di garasi ini.';

  @override
  String get fileRefusedLarge => 'Server tidak menerima berkas sebesar ini. Berkasnya masih ada di perangkat ini.';

  @override
  String get fileLost => 'Perangkat ini kehilangan berkasnya sebelum terkirim. Hapus, lalu tambahkan lagi.';

  @override
  String get openingFile => 'Membuka berkas…';

  @override
  String get fileAway => 'Berkas ini tidak ada di perangkat ini, dan Odometrix tidak dapat dihubungi.';

  @override
  String get fileGone => 'Berkas ini sudah tidak ada di garasi Anda.';

  @override
  String get fileNoPreview =>
      'Berkas ini tidak dapat ditampilkan di sini. Simpan salinannya untuk dibuka di aplikasi lain.';

  @override
  String get saveCopy => 'Simpan salinan';

  @override
  String pageOf(int page, int count) {
    return 'Halaman $page dari $count';
  }

  @override
  String get previousPage => 'Halaman sebelumnya';

  @override
  String get nextPage => 'Halaman berikutnya';

  @override
  String get recordGone => 'Catatan ini tidak ada di perangkat ini.';

  @override
  String get maintenanceAll => 'Semua tugas';

  @override
  String get maintenanceEmpty => 'Frekuensi servis';

  @override
  String get maintenanceNoVisits => 'Tidak ada kunjungan yang cocok di perangkat ini untuk periode ini.';

  @override
  String get maintenanceInvoices => 'Total faktur tercatat';

  @override
  String get maintenanceWhole => 'Termasuk seluruh nilai faktur setiap kunjungan yang cocok.';

  @override
  String maintenanceVisits(int count) {
    return '$count kunjungan';
  }

  @override
  String maintenanceUnknown(int count) {
    return 'Total tidak diketahui · $count';
  }

  @override
  String maintenanceSince(Object date) {
    return 'Kunjungan terakhir pada $date';
  }

  @override
  String maintenanceElapsed(int count) {
    return '$count hari';
  }

  @override
  String maintenanceThrough(Object date, Object value) {
    return '$value hingga $date';
  }

  @override
  String maintenancePrevious(Object interval) {
    return 'Sejak kunjungan sebelumnya · $interval';
  }

  @override
  String get maintenanceFrequency => 'Kunjungan';

  @override
  String get maintenanceTrend => 'Kunjungan dan pengeluaran';

  @override
  String get maintenanceHistory => 'Kunjungan yang cocok';

  @override
  String get visitService => 'Servis';

  @override
  String get visitRepair => 'Perbaikan';

  @override
  String get visitUpgrade => 'Modifikasi';

  @override
  String get visitKind => 'Jenis kunjungan';

  @override
  String get visitWork => 'Pekerjaan';

  @override
  String get visitTotal => 'Total';

  @override
  String get visitPriceHint => 'Kosongkan jika tidak diketahui. Isi 0 jika gratis.';

  @override
  String get visitReading => 'Odometer (opsional)';

  @override
  String get visitMore => 'Bengkel, pekerjaan, dan lainnya';

  @override
  String get visitHint => 'Biaya tiap pekerjaan tidak mengubah total.';

  @override
  String get visitWorkshop => 'Bengkel';

  @override
  String get visitTags => 'Label (pisahkan dengan koma)';

  @override
  String get visitTask => 'Pekerjaan tambahan';

  @override
  String get visitAdd => 'Tambah pekerjaan';

  @override
  String get visitAmount => 'Biaya';

  @override
  String get visitOil => 'Ganti oli';

  @override
  String get visitChain => 'Servis rantai';

  @override
  String get visitTires => 'Ganti ban';

  @override
  String get visitRotate => 'Rotasi ban';

  @override
  String get visitBrakes => 'Servis rem';

  @override
  String get visitBattery => 'Periksa baterai';

  @override
  String get visitSave => 'Simpan kunjungan';

  @override
  String get visitMissing => 'Jelaskan pekerjaan yang dilakukan.';

  @override
  String get visitInvalid => 'Periksa pekerjaan dan biaya. Gunakan maksimal 14 digit bulat dan 3 desimal.';

  @override
  String get visitLength => 'Batasi deskripsi dan bengkel hingga 200 karakter, tiap label 100, dan catatan 5000.';

  @override
  String get visitUnknown => 'Total tidak diketahui';

  @override
  String get visitFree => 'Gratis';

  @override
  String get visitFailed => 'Belum tersimpan. Isian masih ada. Kosongkan ruang atau hapus berkas lalu coba lagi.';

  @override
  String get visitDate => 'Tanggal';

  @override
  String get visitTime => 'Waktu';

  @override
  String visitBelow(String reading, String moment) {
    return 'Lebih rendah dari $reading pada $moment. Periksa angka dan tanggal.';
  }

  @override
  String get logFuel => 'Catat BBM';

  @override
  String get saveFuel => 'Simpan BBM';

  @override
  String get fuelGrade => 'Jenis BBM';

  @override
  String get fuelTotal => 'Total';

  @override
  String get fuelVolume => 'Volume';

  @override
  String get fuelPrice => 'Harga';

  @override
  String get fuelStation => 'SPBU';

  @override
  String get fuelLevel => 'Tangki setelah diisi';

  @override
  String get fillUnknown => 'Tidak tahu';

  @override
  String get fillFull => 'Penuh';

  @override
  String get fillPartial => 'Sebagian';

  @override
  String get fuelMissed => 'Ada pengisian yang belum dicatat';

  @override
  String get fuelCalculated => 'Hasil hitung';

  @override
  String get previousPrice => 'Gunakan harga terakhir';

  @override
  String get fuelRequired => 'Masukkan volume atau total.';

  @override
  String get fuelInvalid =>
      'Periksa angka. Gunakan volume positif, maksimal enam desimal untuk volume dan harga, dan tiga untuk total.';

  @override
  String get fuelTooLong => 'Gunakan maksimal 100 karakter untuk jenis BBM dan 200 untuk SPBU.';

  @override
  String get fuelReading => 'Odometer (opsional)';

  @override
  String get fuelUnavailable => 'Pilih kendaraan yang menggunakan BBM.';

  @override
  String get logCharging => 'Catat pengisian daya';

  @override
  String get saveCharging => 'Simpan pengisian daya';

  @override
  String get chargeLocation => 'Lokasi pengisian';

  @override
  String get chargeHome => 'Rumah';

  @override
  String get chargePublic => 'Umum';

  @override
  String get chargeWork => 'Kantor';

  @override
  String get chargeOther => 'Lainnya';

  @override
  String get chargeEnergy => 'Energi yang diterima (kWh)';

  @override
  String get chargeTariff => 'Tarif per kWh';

  @override
  String get chargeReuse => 'Pakai tarif sebelumnya';

  @override
  String get chargeTotal => 'Biaya total';

  @override
  String get chargeFree => 'Masukkan 0 untuk pengisian gratis.';

  @override
  String get chargeCalculated => 'Total hasil perhitungan';

  @override
  String get chargePower => 'Daya (kW)';

  @override
  String get chargeMinutes => 'Durasi (menit)';

  @override
  String get chargeStart => 'Baterai awal (%)';

  @override
  String get chargeEnd => 'Baterai akhir (%)';

  @override
  String get chargeCurrent => 'Arus';

  @override
  String get chargeUnknown => 'Tidak tahu';

  @override
  String get chargeOdometer => 'Odometer (opsional)';

  @override
  String get chargeVehicle => 'Pilih kendaraan listrik atau hibrida plug-in.';

  @override
  String get chargeNotSaved =>
      'Belum tersimpan. Perangkat ini tidak dapat menyimpan sesi pengisian daya. Isian Anda masih ada di sini. Kosongkan sebagian ruang, lalu coba lagi.';

  @override
  String get chargeRequired => 'Masukkan energi atau biaya total, termasuk 0 jika gratis.';

  @override
  String get chargeInvalid => 'Periksa nilai untuk';

  @override
  String get needsAttention => 'Perlu perhatian';

  @override
  String needsAttentionHint(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count item perlu ditinjau',
      zero: 'Tidak ada yang perlu ditinjau',
    );
    return '$_temp0';
  }

  @override
  String get needsAttentionEmptyTitle => 'Tidak ada yang perlu ditinjau';

  @override
  String get needsAttentionEmpty =>
      'Catatan yang ditolak, suntingan usang, dan dugaan duplikat muncul di sini saat keputusan Anda diperlukan.';

  @override
  String syncLabelAttention(int count) {
    return 'Sinkronisasi: $count perlu perhatian';
  }

  @override
  String notAcceptedSection(int count) {
    return 'Tidak diterima ($count)';
  }

  @override
  String staleEditsSection(int count) {
    return 'Suntingan tersimpan ($count)';
  }

  @override
  String likelyDuplicatesSection(int count) {
    return 'Dugaan duplikat ($count)';
  }

  @override
  String get likelyDuplicate => 'Dugaan duplikat';

  @override
  String get affectedFields => 'Kolom terkait';

  @override
  String get provisionalEffects => 'Dampak sementara';

  @override
  String get attachedFiles => 'Berkas terlampir';

  @override
  String get fieldVehicle => 'Kendaraan';

  @override
  String get fieldCurrency => 'Mata uang';

  @override
  String get fieldAmount => 'Jumlah';

  @override
  String get fieldReading => 'Odometer';

  @override
  String get fieldDateTime => 'Tanggal dan waktu';

  @override
  String get fieldFuel => 'Detail bahan bakar';

  @override
  String get fieldCharging => 'Detail pengisian daya';

  @override
  String get fieldMaintenance => 'Detail perawatan';

  @override
  String get fieldExpense => 'Detail pengeluaran';

  @override
  String get fieldNotes => 'Catatan';

  @override
  String get fieldRelatedRecord => 'Catatan terkait';

  @override
  String get fieldSubmissionId => 'ID pengiriman';

  @override
  String get fieldAccess => 'Akses garasi';

  @override
  String get fieldSession => 'Sesi';

  @override
  String get fieldFileSize => 'Ukuran berkas';

  @override
  String get fieldFileType => 'Jenis berkas';

  @override
  String get fieldStoredFile => 'Berkas tersimpan';

  @override
  String get fieldFileId => 'ID berkas';

  @override
  String get fieldRecordDetails => 'Detail catatan';

  @override
  String get effectHistory => 'Riwayat lokal';

  @override
  String get effectSpending => 'Total pengeluaran';

  @override
  String get effectFuelEfficiency => 'Efisiensi bahan bakar';

  @override
  String get effectChargingEfficiency => 'Efisiensi pengisian daya';

  @override
  String get effectDistance => 'Odometer dan jarak';

  @override
  String effectWaitingFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count berkas terlampir menunggu');
    return '$_temp0';
  }

  @override
  String get effectLocalFileOnly => 'Hanya tersimpan di perangkat ini; belum ada di perangkat lain';

  @override
  String get effectSeparateEdit => 'Tersimpan terpisah di perangkat ini; tidak dihitung dalam Riwayat dan total';

  @override
  String get refusedPowertrain =>
      'Kendaraan ini tidak mendukung jenis energi ini. Pindahkan catatan ini ke kendaraan aktif yang sesuai atau buang.';

  @override
  String get refusedNotFound =>
      'Kendaraan ini tidak lagi tersedia di server. Pindahkan catatan ini ke kendaraan aktif, ekspor, atau buang.';

  @override
  String get refusedRelated => 'Catatan terkait tidak lagi tersedia. Perbaiki tautan atau buang catatan ini.';

  @override
  String get refusedSession =>
      'Sesi Anda berakhir sebelum catatan ini tersinkronisasi. Masuk lagi untuk menyimpan dan mengunggahnya.';

  @override
  String get refusedFields =>
      'Beberapa kolom tidak diterima server. Tinjau dan perbaiki, atau ekspor sebelum membuangnya.';

  @override
  String get refusedConflictHelp =>
      'Server sudah memiliki catatan berbeda dengan ID pengiriman ini. Perbaiki akan menyimpannya dengan ID baru dan tetap menjaga berkasnya.';

  @override
  String get refusedFileConflict =>
      'Server sudah memiliki berkas berbeda dengan ID ini. Coba lagi akan menyimpannya dengan ID baru.';

  @override
  String get correctEntry => 'Perbaiki';

  @override
  String get retryEntry => 'Coba lagi';

  @override
  String get signInAgain => 'Masuk lagi';

  @override
  String get signInPermissionHelp =>
      'Sesi ini masih aktif tanpa izin tulis. Ekspor pekerjaan Anda atau masuk dengan akun berwenang melalui Pengaturan.';

  @override
  String get moveToVehicle => 'Pindahkan ke kendaraan lain';

  @override
  String get chooseNewVehicle => 'Pilih kendaraan aktif';

  @override
  String get openVehicle => 'Buka kendaraan';

  @override
  String get openEntry => 'Buka catatan';

  @override
  String get openFileLabel => 'Buka berkas';

  @override
  String get exportEntry => 'Ekspor';

  @override
  String get discardEntry => 'Buang';

  @override
  String get discardEntryAsk =>
      'Buang catatan ini secara permanen dari perangkat ini? Tindakan ini tidak dapat dibatalkan.';

  @override
  String discardEntryFilesAsk(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Buang catatan ini beserta $count berkas terlampirnya secara permanen dari perangkat ini? Tindakan ini tidak dapat dibatalkan.',
    );
    return '$_temp0';
  }

  @override
  String discardFileAsk(String name) {
    return 'Buang “$name” secara permanen dari perangkat ini? Tindakan ini tidak dapat dibatalkan.';
  }

  @override
  String get confirmDiscard => 'Buang permanen';

  @override
  String get duplicateReason =>
      'Dimasukkan secara terpisah dengan ID pengiriman berbeda (bukan pengiriman ulang). Tidak ada yang digabung atau dihapus otomatis.';

  @override
  String get duplicateSameTime => 'Menit yang sama';

  @override
  String duplicateMinutesApart(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Selisih $count menit');
    return '$_temp0';
  }

  @override
  String duplicateHoursApart(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Selisih $count jam');
    return '$_temp0';
  }

  @override
  String get keepBoth => 'Simpan keduanya';

  @override
  String get removeThisEntry => 'Hapus catatan ini';

  @override
  String get removeDuplicateAsk => 'Hapus catatan ini dari Riwayat? Catatan lainnya dan berkasnya tetap utuh.';

  @override
  String removeDuplicateFilesAsk(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Hapus catatan ini beserta $count berkas terlampirnya? Buka dulu jika ingin menyimpan salinan. Catatan lainnya tetap utuh.',
    );
    return '$_temp0';
  }

  @override
  String get synced => 'Tersinkronisasi';

  @override
  String get noFiles => 'Tidak ada';

  @override
  String get compareVehicle => 'Kendaraan';

  @override
  String get compareType => 'Jenis';

  @override
  String get compareTime => 'Waktu';

  @override
  String get compareCost => 'Biaya';

  @override
  String get compareReading => 'Odometer';

  @override
  String get compareFiles => 'Berkas';

  @override
  String get openNeedsAttention => 'Buka Perlu perhatian';

  @override
  String currencyUpdatedNotice(String oldCurrency, String newCurrency) {
    return 'Catatan ini disimpan dalam $oldCurrency. Menyimpan akan mengubahnya ke $newCurrency — periksa jumlahnya terlebih dahulu.';
  }

  @override
  String reassignedNotice(String vehicle) {
    return 'Dipindahkan ke $vehicle dan masuk antrean sinkronisasi.';
  }

  @override
  String get staleEditChanged =>
      'Catatan di server berubah di perangkat lain. Tinjau suntingan Anda terhadap versi terbaru, ekspor, atau buang.';

  @override
  String get staleEditGone => 'Catatan asli telah dihapus. Tinjau, ekspor, atau buang suntingan tersimpan Anda.';

  @override
  String get unknownVehicle => 'Kendaraan tidak tersedia';

  @override
  String get garageName => 'Nama garasi';

  @override
  String get garageNameMissing => 'Masukkan nama garasi.';

  @override
  String get garageNameTooLong => 'Gunakan maksimal 80 karakter.';

  @override
  String get currencyInvalid => 'Masukkan kode ISO 4217 tiga huruf seperti IDR atau USD.';

  @override
  String get currencyHint => 'Kode ISO 4217 tiga huruf. Terkunci setelah catatan pertama dengan jumlah uang disimpan.';

  @override
  String get currencyLocked => 'Terkunci';

  @override
  String currencyLockedHelp(String code) {
    return 'Mata uang terkunci ke $code karena garasi ini sudah memiliki catatan dengan jumlah uang. Jumlah yang tercatat tetap menggunakan mata uang aslinya dan tidak pernah dikonversi atau diubah labelnya.';
  }

  @override
  String get garageOwnerOnly => 'Hanya pemilik garasi yang dapat mengubah nama atau mata uang.';

  @override
  String get garageSaved => 'Pengaturan garasi tersimpan.';

  @override
  String get garageSaveOffline =>
      'Odometrix tidak dapat dihubungi, sehingga pengaturan garasi tidak berubah. Periksa koneksi Anda dan coba lagi.';

  @override
  String get garageSettingsHint => 'Nama dan mata uang';

  @override
  String get documentsSettingsHint => 'Profil kendaraan, STNK, dan asuransi';

  @override
  String get syncStorageHint => 'Salinan luring dan pembersihan aman';

  @override
  String cachedFilesSummary(String size) {
    return 'Berkas tembolok: $size';
  }

  @override
  String get recordedSpending => 'Belanja tercatat';

  @override
  String get historySearchLabel => 'Cari riwayat';

  @override
  String get historySearchHint => 'Cari deskripsi, bengkel, SPBU, tag';

  @override
  String get filters => 'Filter';

  @override
  String get clearFilters => 'Hapus filter';

  @override
  String get clearSearch => 'Hapus pencarian';

  @override
  String get recordTypeFilter => 'Jenis catatan';

  @override
  String get maintenanceCategoryFilter => 'Kategori perawatan';

  @override
  String get expenseCategoryFilter => 'Kategori pengeluaran';

  @override
  String get tagsFilter => 'Tag';

  @override
  String get fuelGradeFilter => 'Jenis bahan bakar';

  @override
  String get dateRangeFilter => 'Rentang tanggal';

  @override
  String get dateRangeAll => 'Semua waktu';

  @override
  String get dateRangeThisMonth => 'Bulan ini';

  @override
  String get dateRangeLastMonth => 'Bulan lalu';

  @override
  String get dateRangeLast3Months => '3 bulan terakhir';

  @override
  String get dateRangeLast6Months => '6 bulan terakhir';

  @override
  String get dateRangeLast12Months => '12 bulan terakhir';

  @override
  String get dateRangeThisYear => 'Tahun ini';

  @override
  String get dateRangeCustom => 'Khusus';

  @override
  String get startDate => 'Tanggal mulai';

  @override
  String get endDate => 'Tanggal akhir';

  @override
  String get historyNoMatchesTitle => 'Tidak ada catatan yang cocok';

  @override
  String get historyNoMatches => 'Tidak ada catatan yang sesuai dengan pencarian atau filter Anda saat ini.';

  @override
  String get historyTableDate => 'Tanggal';

  @override
  String get historyTableVehicle => 'Kendaraan';

  @override
  String get historyTableSummary => 'Jenis / Ringkasan';

  @override
  String get historyTableMeasure => 'Odometer / Jumlah';

  @override
  String get historyTableStatus => 'Status / Berkas';

  @override
  String get historyTableAmount => 'Jumlah tercatat';

  @override
  String historyFilterCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count filter aktif');
    return '$_temp0';
  }

  @override
  String historyMatchingCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count catatan cocok');
    return '$_temp0';
  }

  @override
  String historyCustomRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String historyFromDate(String date) {
    return 'Dari $date';
  }

  @override
  String historyUntilDate(String date) {
    return 'Sampai $date';
  }

  @override
  String get statsTabCosts => 'Biaya';

  @override
  String get statsTabEnergy => 'Energi';

  @override
  String get statsTabDistance => 'Jarak';

  @override
  String get statsTabMaintenance => 'Perawatan';

  @override
  String get statsPeriod => 'Periode';

  @override
  String get statsPeriodThisMonth => 'Bulan ini';

  @override
  String get statsPeriodLastMonth => 'Bulan lalu';

  @override
  String get statsPeriodLast3Months => '3 bulan terakhir';

  @override
  String get statsPeriodLast6Months => '6 bulan terakhir';

  @override
  String get statsPeriodLast12Months => '12 bulan terakhir';

  @override
  String get statsPeriodThisYear => 'Tahun ini';

  @override
  String get statsPeriodAllTime => 'Semua waktu';

  @override
  String get statsPeriodCustom => 'Tanggal khusus';

  @override
  String get statsStartDate => 'Tanggal mulai';

  @override
  String get statsEndDate => 'Tanggal selesai';

  @override
  String get statsApplyDates => 'Terapkan tanggal';

  @override
  String get statsDateOrderError => 'Tanggal selesai harus sama dengan atau setelah tanggal mulai.';

  @override
  String get statsActiveOnly => 'Aktif saja';

  @override
  String get statsDistanceCovered => 'Jarak tempuh';

  @override
  String statsCoveredRange(String start, String end) {
    return 'Cakupan $start – $end';
  }

  @override
  String statsCoveredSingle(String date) {
    return 'Cakupan $date';
  }

  @override
  String get statsEstimatedBoundary => 'Batas diperkirakan';

  @override
  String get statsMinimumGap => 'Minimal · ada celah odometer';

  @override
  String get statsPartialHistory => 'Riwayat luring sebagian';

  @override
  String get statsIncompleteHistory =>
      'Riwayat luring di perangkat ini belum lengkap. Total mungkin belum mencakup catatan yang belum dimuat hingga tersinkronisasi.';

  @override
  String get statsDailyUsage => 'Pemakaian harian';

  @override
  String get statsWeeklyUsage => 'Pemakaian mingguan';

  @override
  String get statsMonthlyUsage => 'Pemakaian bulanan';

  @override
  String get statsYearlyUsage => 'Pemakaian tahunan';

  @override
  String get statsTapToInspect => 'Ketuk batang untuk detail';

  @override
  String get statsNoCoverage => 'Belum ada cakupan';

  @override
  String get statsByVehicle => 'Per kendaraan';

  @override
  String get statsMeterHistory => 'Riwayat odometer';

  @override
  String get statsBoundaryReading => 'Angka batas';

  @override
  String get statsNeedMoreReadingsTitle => 'Perlu satu angka lagi';

  @override
  String get statsNeedMoreReadings =>
      'Satu angka menunjukkan odometer, bukan jarak tempuh. Tambahkan satu angka lagi untuk melihat jarak dan tren di sini.';

  @override
  String get statsDiscontinuityOnlyTitle => 'Jarak tidak diketahui pada periode ini';

  @override
  String get statsDiscontinuityOnly =>
      'Penurunan atau penggantian odometer yang belum selesai mencakup rentang ini, sehingga jarak tidak ditebak.';

  @override
  String get costEnergy => 'Energi';

  @override
  String get costRunning => 'Operasional';

  @override
  String get costTotal => 'Total';

  @override
  String get costIncludes =>
      'Energi mencakup BBM dan pengisian daya. Operasional juga mencakup perawatan. Total juga mencakup pengeluaran terpisah.';

  @override
  String get costEmpty => 'Belum ada nominal tercatat dalam periode ini.';

  @override
  String get costCoverage => 'Biaya per jarak perlu data jarak berkesinambungan untuk periode yang sama.';

  @override
  String get costArchived => 'Riwayat arsip belum terverifikasi';

  @override
  String get costCurrency => 'Nominal dalam mata uang lain tidak disertakan.';

  @override
  String get costCategories => 'Per kategori';

  @override
  String get costTrend => 'Tren pengeluaran';

  @override
  String get costPending => 'Termasuk pembayaran yang belum tersinkron';

  @override
  String get statsChargingCosts => 'Biaya energi tercatat';

  @override
  String get statsChargingEmpty => 'Tidak ada catatan bahan bakar atau pengisian daya pada periode ini';

  @override
  String get statsChargingMixed => 'Jarak tidak dapat dipisah per sumber energi.';

  @override
  String get statsChargingPartial => 'Cakupan sebagian';

  @override
  String get statsChargingShow => 'Lihat catatan energi';

  @override
  String get statsChargingHide => 'Sembunyikan catatan energi';

  @override
  String get statsChargingUnmatched => 'Tidak ada jarak yang sesuai';

  @override
  String get statsChargingMissing => 'Sebagian biaya atau jumlah belum tercatat.';

  @override
  String get statsFuelEconomy => 'Konsumsi bahan bakar';

  @override
  String get statsFuelPeriod => 'Tangki penuh terakhir pada tiap interval dalam periode ini';

  @override
  String get statsFuelSparse =>
      'Diperlukan dua tangki penuh dengan bacaan odometer dan volume pengisian yang diketahui di antaranya.';

  @override
  String get statsFuelPrice => 'Harga satuan rata-rata';

  @override
  String get statsFuelMixed => 'Campuran jenis BBM';

  @override
  String get statsFuelUnnamed => 'Jenis BBM tidak dicatat';

  @override
  String get statsFuelOpening => 'Tangki awal · volume tidak dihitung';

  @override
  String get statsFuelClosing => 'Tangki akhir';

  @override
  String get statsFuelAll => 'Semua jenis BBM';

  @override
  String get statsFuelHybrid =>
      'Hibrida plug-in juga bisa menggunakan listrik sehingga jarak per satuan BBM tidak tersedia.';

  @override
  String get careAdd => 'Tambah pengingat';

  @override
  String get careUpcoming => 'Mendatang';

  @override
  String get carePlanned => 'Rencana';

  @override
  String careGroup(String name, int count) {
    return '$name · $count';
  }

  @override
  String get careOverdue => 'Terlambat';

  @override
  String get careDue => 'Jatuh tempo';

  @override
  String get careDueSoon => 'Segera';

  @override
  String get careOnTrack => 'Sesuai jadwal';

  @override
  String get careNoDue => 'Tanpa tenggat';

  @override
  String get careToday => 'Hari ini';

  @override
  String careDaysLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Sisa $count hari');
    return '$_temp0';
  }

  @override
  String careDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count hari lalu');
    return '$_temp0';
  }

  @override
  String careDistanceLeft(String distance) {
    return 'Sisa $distance';
  }

  @override
  String careDistancePast(String distance) {
    return 'Lewat $distance';
  }

  @override
  String get careDistanceReached => 'Jarak tercapai';

  @override
  String get careNeedsReading => 'Tambahkan angka odometer untuk melihat sisa jarak';

  @override
  String careEither(String first, String second) {
    return '$first atau $second';
  }

  @override
  String careSnoozed(String date) {
    return 'Ditunda hingga $date';
  }

  @override
  String get careLastReading => 'Angka terakhir';

  @override
  String get careFinish => 'Tandai selesai';

  @override
  String get careFinishAsk => 'Tandai selesai? Tidak ada yang ditambahkan ke Riwayat atau pengeluaran.';

  @override
  String get careFinished => 'Selesai';

  @override
  String get careSnooze => 'Tunda';

  @override
  String get careSnoozeHint => 'Menjeda pemberitahuan. Tenggatnya tetap sama.';

  @override
  String get careSnoozeUntil => 'Tunda hingga';

  @override
  String get careTomorrow => 'Besok';

  @override
  String get careNextWeek => 'Minggu depan';

  @override
  String get careChooseDate => 'Pilih tanggal';

  @override
  String get careWake => 'Akhiri penundaan';

  @override
  String get careReschedule => 'Jadwalkan ulang';

  @override
  String get careSchedule => 'Jadwalkan';

  @override
  String get careRescheduleHint => 'Ubah tanggal atau jaraknya';

  @override
  String get careEditHint => 'Judul, catatan, dan tenggat';

  @override
  String get careDelete => 'Hapus pengingat';

  @override
  String get careDeleteAsk => 'Hapus pengingat ini untuk selamanya?';

  @override
  String get careReminder => 'Pengingat';

  @override
  String get careEdit => 'Ubah pengingat';

  @override
  String get careTitle => 'Apa yang perlu dilakukan?';

  @override
  String get careTitleMissing => 'Isi apa yang perlu dilakukan.';

  @override
  String get careTitleLong => 'Gunakan maksimal 200 karakter.';

  @override
  String get careDueDate => 'Tanggal tenggat (opsional)';

  @override
  String careDueOdometer(String unit) {
    return 'Tenggat pada odometer (opsional) ($unit)';
  }

  @override
  String get careDueHint =>
      'Kosongkan keduanya agar tetap di Rencana. Jika keduanya diisi, yang lebih dulu tercapai yang berlaku.';

  @override
  String get careSave => 'Simpan pengingat';

  @override
  String get careSaved => 'Tersimpan di Perawatan';

  @override
  String get careFromNote => 'Buat pengingat';

  @override
  String get careGone => 'Pengingat ini sudah tidak ada. Sudah selesai atau dihapus.';

  @override
  String get careChanged => 'Pengingat ini berubah di perangkat lain. Periksa lagi sebelum mengubahnya.';

  @override
  String get careRefused => 'Anda tidak dapat mengubah pengingat ini.';

  @override
  String get careUnconfirmed => 'Odometrix tidak dapat dihubungi. Mengubah pengingat perlu koneksi. Coba lagi.';

  @override
  String get careOpening => 'Membuka pengingat Anda…';

  @override
  String get careNotHere => 'Pengingat Anda belum ada di perangkat ini. Pengingat dimuat setelah Anda tersambung.';

  @override
  String get careHowOften => 'Seberapa sering?';

  @override
  String get careOnce => 'Sekali';

  @override
  String get careRepeats => 'Berulang';

  @override
  String get careByTime => 'Ulangi menurut waktu (opsional)';

  @override
  String careByDistance(String unit) {
    return 'Ulangi menurut jarak (opsional) ($unit)';
  }

  @override
  String get carePeriod => 'Satuan waktu';

  @override
  String get careUnitDays => 'hari';

  @override
  String get careUnitWeeks => 'minggu';

  @override
  String get careUnitMonths => 'bulan';

  @override
  String get careUnitYears => 'tahun';

  @override
  String get careRepeatHint => 'Jika keduanya diisi, yang lebih dulu tercapai yang berlaku.';

  @override
  String get careRepeatMissing => 'Isi seberapa sering berulang, menurut waktu atau jarak.';

  @override
  String careWholeNumber(int least) {
    return 'Masukkan bilangan bulat dari $least sampai 999.';
  }

  @override
  String get careNextWhen => 'Kapan jatuh tempo berikutnya?';

  @override
  String get careFromLast => 'Dari terakhir';

  @override
  String get careKnown => 'Saya tahu';

  @override
  String get careLastDone => 'Terakhir dikerjakan';

  @override
  String get careLastMissing => 'Isi kapan terakhir dikerjakan.';

  @override
  String careLastOdometer(String unit) {
    return 'Odometer saat itu (opsional) ($unit)';
  }

  @override
  String careFromVisit(String date) {
    return 'Dari kunjungan $date';
  }

  @override
  String get careNext => 'Berikutnya';

  @override
  String get careNextDate => 'Tanggal berikutnya (opsional)';

  @override
  String careNextOdometer(String unit) {
    return 'Odometer berikutnya (opsional) ($unit)';
  }

  @override
  String get careNextMissing => 'Isi tanggal atau angka odometer berikutnya.';

  @override
  String get careAwaits => 'Jarak mulai dihitung setelah Anda mengisi angka odometer saat terakhir dikerjakan.';

  @override
  String careMoreAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count lainnya perlu perhatian');
    return '$_temp0';
  }

  @override
  String careAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count perlu perhatian');
    return '$_temp0';
  }

  @override
  String get careOpens => 'Membuka Perawatan';

  @override
  String get careAwaitsTag => 'Perlu angka terakhir';

  @override
  String get careMore => 'Pengaturan lain';

  @override
  String get careMoreHint => 'Perhitungan dan peringatan';

  @override
  String get careWarnMoreHint => 'Kapan Anda diperingatkan';

  @override
  String get careBasis => 'Hitung berikutnya dari';

  @override
  String get careBasisDone => 'Saat selesai';

  @override
  String get careBasisDue => 'Tenggatnya';

  @override
  String get careBasisHint => 'Tenggat cocok untuk perpanjangan seperti asuransi.';

  @override
  String get careWarnDays => 'Peringatkan sebelum tanggal (hari)';

  @override
  String careWarnDistance(String unit) {
    return 'Peringatkan sebelum jarak ($unit)';
  }

  @override
  String careWarnHint(String ahead) {
    return 'Kosongkan untuk otomatis: $ahead sebelumnya.';
  }

  @override
  String careDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count hari');
    return '$_temp0';
  }

  @override
  String careBoth(String first, String second) {
    return '$first dan $second';
  }

  @override
  String get careWarning => 'Peringatan';

  @override
  String careAhead(String ahead) {
    return '$ahead sebelumnya';
  }

  @override
  String careEvery(String interval) {
    return 'Setiap $interval';
  }

  @override
  String careEveryDay(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count hari', one: 'hari');
    return '$_temp0';
  }

  @override
  String careEveryWeek(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count minggu', one: 'minggu');
    return '$_temp0';
  }

  @override
  String careEveryMonth(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count bulan', one: 'bulan');
    return '$_temp0';
  }

  @override
  String careEveryYear(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: '$count tahun', one: 'tahun');
    return '$_temp0';
  }

  @override
  String get careCounts => 'Dihitung dari';

  @override
  String get carePause => 'Jeda';

  @override
  String get carePauseHint => 'Menghentikan peringatan sampai Anda melanjutkan';

  @override
  String get carePaused => 'Dijeda';

  @override
  String get careResume => 'Lanjutkan';

  @override
  String careReadingOld(int count) {
    String _temp0 = intl.Intl.pluralLogic(count, locale: localeName, other: 'Angka $count hari lalu');
    return '$_temp0';
  }

  @override
  String careReadingOldNote(int count) {
    return 'Angka odometer terakhir sudah $count hari, jadi sisa jarak mungkin lebih sedikit.';
  }

  @override
  String get careUpdateReading => 'Perbarui odometer';

  @override
  String get careUpdateReadingHint => 'Menampilkan sisa jarak sebenarnya';

  @override
  String get careDeleteSchedule => 'Hapus jadwal';

  @override
  String get careDeleteScheduleAsk => 'Hapus jadwal ini untuk selamanya? Kunjungan sebelumnya tetap ada di Riwayat.';

  @override
  String get careFromRecord => 'Jadwalkan berikutnya';

  @override
  String get careVisitNext => 'Jadwalkan berikutnya';

  @override
  String get careVisitNextHint => 'Terbuka setelah kunjungan ini disimpan';

  @override
  String get careVisitLogged => 'Kunjungan tersimpan. Pilih kapan jatuh tempo berikutnya.';

  @override
  String get careStaleAfter => 'Tandai angka odometer lama setelah (hari)';

  @override
  String get careCompletes => 'Menyelesaikan';

  @override
  String careThen(String when) {
    return 'Berikutnya $when';
  }

  @override
  String get careCloses => 'Menutup pengingat ini';

  @override
  String get careAwaitsHere => 'Jarak mulai dihitung setelah Anda mengisi angka odometer.';

  @override
  String get careTakenHint => 'Sudah diselesaikan catatan lain';

  @override
  String careTaken(String title) {
    return '$title sudah diselesaikan catatan lain. Catatan ini tidak memajukannya lagi.';
  }

  @override
  String get careTakenTag => 'Pengingat sudah selesai';

  @override
  String get careVanished => 'Pengingat yang diselesaikannya sudah dihapus.';

  @override
  String careCompleted(String titles) {
    return 'Menyelesaikan $titles';
  }

  @override
  String careEarlier(String date, String titles) {
    return 'Ini terjadi pada $date. Menyimpannya juga menyelesaikan $titles.';
  }

  @override
  String careEarlierMoves(String date, String title, String when) {
    return 'Ini terjadi pada $date. Menyimpannya juga memindahkan $title ke $when.';
  }

  @override
  String careCorrects(String titles) {
    return 'Menyimpan ini juga mengubah jadwal berikutnya untuk $titles, kecuali jika sudah Anda pindahkan.';
  }

  @override
  String get careConfirmSave => 'Konfirmasi dan simpan';

  @override
  String get careReopens => 'Pengingat yang diselesaikannya terbuka lagi, kecuali jika jadwalnya sudah Anda ubah.';

  @override
  String get careLogWork => 'Catat pekerjaan ini';

  @override
  String get careLogPayment => 'Catat pembayaran ini';

  @override
  String get careAddReading => 'Tambah angka terakhir';

  @override
  String get careAddReadingHint => 'Membuka catatan yang memerlukannya';

  @override
  String get careProvisional => 'Anda dapat mengubah pengingat ini setelah catatan sebelumnya tersinkron.';

  @override
  String get careKind => 'Apa jenisnya?';

  @override
  String get careWork => 'Pekerjaan';

  @override
  String get carePayment => 'Pembayaran';

  @override
  String careUsualAmount(String currency) {
    return 'Jumlah biasanya (opsional) ($currency)';
  }

  @override
  String get careUsual => 'Jumlah biasanya';

  @override
  String get careUsualHint => 'Mengisi formulir pengeluaran. Hanya pembayaran tersimpan yang dihitung.';

  @override
  String get careRenewals => 'Perpanjangan tetap pada tanggalnya, meski Anda membayar lebih awal.';

  @override
  String careFromPayment(String date) {
    return 'Dari pembayaran $date';
  }

  @override
  String careReopensNamed(String titles) {
    return 'Menyimpan ini membuka lagi $titles, kecuali jika jadwalnya sudah Anda ubah.';
  }

  @override
  String get careDueDateHint => 'Kosongkan agar tetap di Rencana.';

  @override
  String get notifications => 'Notifikasi';

  @override
  String get notificationsHint => 'Jumlah di Perawatan, pesan, dan pengingat odometer';

  @override
  String get notifyInApp => 'Di aplikasi';

  @override
  String get notifyCount => 'Jumlah di Perawatan';

  @override
  String get notifyCountHint => 'Berapa hal yang perlu perhatian. Yang ditunda dan dijeda tidak dihitung.';

  @override
  String get notifyNtfy => 'Pesan lewat ntfy';

  @override
  String get notifySend => 'Kirim pesan ke saya';

  @override
  String notifySendHint(String server) {
    return 'Satu pesan setiap kali sesuatu segera, sudah, atau lewat jatuh tempo. Judul, tanggal, dan nama kendaraan melewati $server.';
  }

  @override
  String get notifyNoNtfy => 'Instalasi ini sekarang tidak mengirim pesan. Administrator bisa menyalakan ntfy.';

  @override
  String get notifyServer => 'Server';

  @override
  String get notifyTopic => 'Topik';

  @override
  String get notifySubscribe =>
      'Berlangganan topik ini di aplikasi ntfy. Siapa pun yang tahu topiknya bisa membaca pesannya, jadi simpan untuk Anda sendiri.';

  @override
  String get notifyCopy => 'Salin topik';

  @override
  String get notifyCopied => 'Topik disalin.';

  @override
  String get notifyNotCopied => 'Topik tidak dapat disalin. Pilih teksnya dan salin sendiri.';

  @override
  String get notifyNewTopic => 'Topik baru';

  @override
  String get notifyNewTopicAsk => 'Ponsel Anda tidak menerima pesan lagi sampai berlangganan topik yang baru.';

  @override
  String get notifyNewTopicDone =>
      'Berlangganan topik yang baru di aplikasi ntfy. Topik lama tidak menerima apa pun lagi.';

  @override
  String notifyLanguage(String language, String zone) {
    return 'Pesan dalam $language dan mengikuti waktu $zone.';
  }

  @override
  String get notifyFailing =>
      'Pesan terakhir mungkin tidak sampai. Perawatan selalu menunjukkan yang perlu perhatian, dan semua catatan Anda aman.';

  @override
  String get notifyNotHere => 'Pengaturan notifikasi tidak dapat dibuka. Periksa koneksi Anda.';

  @override
  String get notifyWhich => 'Yang dihitung';

  @override
  String get notifyAll => 'Semua';

  @override
  String get notifyChosen => 'Hanya pilihan';

  @override
  String get notifyOdometer => 'Pengingat odometer';

  @override
  String get notifyOdometerEvery => 'Minta angka setiap (hari)';

  @override
  String get notifyOff => 'Mati';

  @override
  String get notifyOdometerHint =>
      'Muncul di Perawatan, dan lewat ntfy jika menyala. Tidak untuk kendaraan yang odometernya sudah Anda catat dalam waktu itu.';

  @override
  String get odometerNote => 'Catat odometer';

  @override
  String odometerLast(String date) {
    return 'Angka terakhir $date';
  }

  @override
  String get exportHistory => 'Ekspor atau cetak';

  @override
  String get exportStats => 'Ekspor';

  @override
  String get exportDates => 'Tanggal';

  @override
  String get exportNoFilters => 'Tidak ada';

  @override
  String get exportCsv => 'Simpan sebagai CSV';

  @override
  String get exportCsvHint => 'Semua catatan yang cocok, untuk spreadsheet';

  @override
  String get exportPrint => 'Cetak';

  @override
  String get exportPrintHint => 'Halaman sederhana di tab baru';

  @override
  String get exportRecords => 'Simpan catatan';

  @override
  String get exportRecordsHint => 'Semua entri di balik hasil ini';

  @override
  String get exportResults => 'Simpan hasil';

  @override
  String get exportResultsHint => 'Total, biaya per jarak, dan nilai grafik';

  @override
  String get exportAsEntered =>
      'Nominal, odometer, dan satuan tetap seperti yang Anda masukkan. Berkas hanya disebut namanya dan tidak disertakan.';

  @override
  String get exportWorkedOut => 'Server menghitung ulang hasilnya dari semua catatan yang tersinkron.';

  @override
  String get exportWorking => 'Menyiapkan…';

  @override
  String exportWaiting(int count) {
    return '$count perubahan masih di perangkat ini dan belum disertakan sampai tersinkron.';
  }

  @override
  String exportSaved(String name) {
    return 'Tersimpan: $name';
  }

  @override
  String get exportEmpty => 'Tidak ada catatan yang cocok. Tidak ada yang disimpan.';

  @override
  String get exportOffline => 'Odometrix tidak dapat dihubungi. Sambungkan, lalu coba lagi. Tidak ada yang disimpan.';
}
