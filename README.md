# MyPay

Proyek pengembangan terpisah untuk aplikasi **MyPay**. Branch sumber `main` tidak diubah.

## Identitas
- Nama aplikasi: MyPay
- Monogram: MpY
- Tagline: Belanja Sekarang, Bayar Nanti
- Application ID Android yang direncanakan: `id.mypay.mypay`
- Deep link autentikasi: `mypay://auth-callback`
- Branch: `mypay-clone`

## Build Android
Workflow `.github/workflows/mypay-apk.yml` membuat platform Android secara otomatis dan menghasilkan APK debug sebagai artifact GitHub Actions.

Sebelum build dapat berjalan, tambahkan konfigurasi Firebase Android khusus MyPay:
`firebase/mypay-google-services.json`

Daftarkan aplikasi Android dengan package name persis `id.mypay.mypay` di proyek Firebase BARU. Jangan memakai `firebase/google-services.json` milik KreditKu.

## Pekerjaan integrasi yang masih diperlukan
1. Siapkan proyek Supabase BARU untuk MyPay. Jangan memakai database KreditKu.
2. Setelah proyek tersedia, konfigurasi URL, publishable/anon key, dan redirect URL `mypay://auth-callback` di aplikasi.
3. Migrasikan autentikasi, katalog merchant, produk, pesanan, limit pembiayaan, cicilan, notifikasi, dan hak akses Admin/Merchant/Pelanggan ke skema MyPay.
4. Terapkan ikon launcher final MpY dan lakukan uji fungsi sebelum APK dinyatakan siap.

## Catatan sumber
Isi aplikasi Flutter yang diwarisi dari repository sumber masih memiliki implementasi dan merek Freshin Gadget/KreditKu serta koneksi backend lama. Branch ini baru menyiapkan identitas proyek dan jalur build terpisah; belum boleh dipakai untuk transaksi MyPay sampai backend baru dan alur marketplace selesai.
