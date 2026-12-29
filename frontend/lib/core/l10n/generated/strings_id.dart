// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'strings.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class StringsId extends Strings {
  StringsId([String locale = 'id']) : super(locale);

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
  String get homeEmpty =>
      'Menambahkan kendaraan belum tersedia di versi ini. Setelah ada, odometer, pengeluaran, dan pekerjaan berikutnya tampil di sini.';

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
  String captureLater(String kind) {
    return '$kind belum bisa dicatat. Fitur ini hadir di versi berikutnya.';
  }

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
  String get exampleNote => 'Angka contoh. Pilihan ini tersimpan di browser ini.';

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
}
