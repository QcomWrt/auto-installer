# setup-autoscript-compat — versi tanpa lisensi (untuk pengujian)

Versi ini dibuat dari skrip asli setelah semua bagian lisensi, token lisensi, dan
alur update berbasis server lisensi dihapus. Tujuannya: menguji instalasi tanpa
gerbang lisensi. Setelah sistem lisensi diperbaiki, bagian-bagian itu perlu
ditambahkan lagi.

## Struktur

```
autoscript-split/
├── setup-autoscript-compat.sh   # skrip utama: konfigurasi, pemuat bagian, main() (urutan langkah install)
├── lib/                          # 29 bagian fungsi, dikelompokkan per domain (urut nama file)
├── build.sh                      # menggabungkan bundle menjadi satu file
└── dist/
    └── setup-autoscript-compat.sh  # hasil build satu file, untuk UPDATE_SCRIPT_URL
```

## Cara kerja

- Skrip utama menyimpan kode top-level (konfigurasi, prompt domain, validasi OS) dengan urutan yang sama dengan aslinya.
- Di awal, skrip utama men-`source` semua `lib/*.sh`. Definisi fungsi tidak menjalankan apa pun.
- `main()` berisi urutan langkah install (`run_install_step ...`) dan memanggil fungsi dari bagian yang sesuai.
- Header setiap bagian mencantumkan langkah install yang memanggil fungsinya.

## Menjalankan

- Pengembangan (bundle): `bash setup-autoscript-compat.sh` dari folder ini.
- Distribusi: `bash build.sh`, lalu unggah `dist/setup-autoscript-compat.sh` ke `UPDATE_SCRIPT_URL`. Updater dan resume install menyalin satu file, jadi endpoint harus menyajikan file dari `dist/`, bukan bundle.

## Yang dihapus

- Gerbang lisensi saat install (`enforce_install_license`, langkah `00_license`) dan pengecekan lisensi di `main()` jalur update.
- Lease guard (`setup_license_guard`, langkah `25b_license_guard`), termasuk file `/etc/sc-qproject-license*`, unit systemd, dan drop-in `10-sc-license.conf`.
- Middleware lisensi di API (`runtimeLicenseGuard`), refresh lisensi di endpoint unlock dan registrasi, serta endpoint `/internal/sc-registration-meta`.
- Gerbang akses lisensi di menu CLI (`enforce_menu_license_access`, lock screen lisensi), pembacaan lisensi di dashboard, dan item menu "Setting Auto Update Bot" (nomor 14, dibiarkan kosong).
- Auto-update berbasis server lisensi: `setup_auto_pull_update_timer`, timer `sc-qproject-pull-update`, `sc-qproject-pull-summary-update`, dan `sc-qproject-god-update`, beserta variabel `AUTO_PULL_UPDATE_*`.
- Verifikasi tanda tangan manifest update (signed manifest) di `update_script_from_repo`, `install_summary_api_qproject`, dan update manager.
- Unduhan otomatis paket HC dari License API. Sekarang paket HC diunduh dari `SLOWDNS_HC_PACKAGE_URL` (mis. raw GitHub). Hash arsip dan binary tetap diverifikasi. Tanpa URL, pasang dengan arsip lokal.
- Variabel `LICENSE_*`, `SC_UPDATE_KEY`, dan `SC_DISTRIBUTION_ID`, termasuk header `# SC_DISTRIBUTION_ID=` di skrip.

## Yang sengaja dipertahankan

- **`API_AUTH_TOKEN`** (dan `AUTH_TOKEN`) tetap dipakai. Token ini dibuat lokal saat install dan menjadi satu-satunya pengecekan Bearer untuk endpoint `/vps/*`. Menghapusnya membuat endpoint itu terbuka di port publik. Jika ingin dihapus juga, ini keputusan terpisah.
- **Endpoint `/internal/sc-access-lock`** (kontrol akses dari bot). Bukan lisensi murni, tetapi status `natural_expired` di dalamnya berkaitan dengan masa berlaku. Perlu ditinjau.
- **Pembersihan uninstall** untuk unit `pull-update`, `pull-summary-update`, dan `god-update`. Ini hanya membersihkan sisa instalasi lama.
- Update manager (snapshot dan rollback), auto-backup, auto-reboot, dan layanan lainnya tidak terkait lisensi.

## Catatan

- Update skrip sekarang tidak memverifikasi tanda tangan. Verifikasi itu ada di jalur lisensi yang dihapus.
- Skrip asli (dengan lisensi) tidak diubah. Ada di folder uploads.

## Verifikasi yang sudah dilakukan

- `bash -n` lolos untuk skrip utama, semua `lib/*.sh`, dan `dist/`.
- `node --check` lolos untuk api.js, ssh-ws.js, iplimit-checker.js, dan bot-panel.js (diambil dari heredoc di dist).
- Heredoc menu CLI lolos `bash -n`.
- `--version` berjalan dari bundle dan dari dist (`V.QPJ.152`).
- Tidak ada variabel lisensi yang masih dipakai tanpa definisi di dist.
- Unduhan HC dari URL diuji dengan `slowdns-linux-amd64_tar.gz` (hash arsip dan binary cocok; URL salah dan arsip rusak ditolak).
- Audit fungsi: 8 fungsi bash dihapus, tidak ada pemanggil yang tertinggal.

## Belum diuji

- Instalasi penuh di VPS Debian atau Ubuntu. Perlu dijalankan di server sungguhan sebelum dianggap berhasil.
