# MyPay

Proyek kloning terpisah dari KreditKu untuk pengembangan aplikasi marketplace multi-merchant MyPay.

## Identitas
- Nama aplikasi: MyPay
- Monogram logo: MpY
- Tagline: Belanja Sekarang, Bayar Nanti
- Branch pengembangan: `mypay-clone`
- Branch sumber asli: `main` (tidak diubah)

## Konsep aplikasi
Satu aplikasi untuk pelanggan, merchant, dan admin. Setiap merchant mengelola katalog produk sendiri; pelanggan menjelajahi toko mitra di dalam aplikasi, memilih produk, lalu mengajukan checkout sesuai skema pembiayaan yang akan ditetapkan.

## Status persiapan
Branch ini dibuat terpisah dan metadata Flutter sudah diganti menjadi `mypay`. Repository sumber saat ini belum menyertakan folder platform Android (`android/`), sehingga belum dapat dibangun menjadi APK Android. Konfigurasi Android, application ID unik, Firebase Android config, ikon launcher, dan pemisahan branding di UI harus disiapkan sebelum build APK.

## Catatan penting
Jangan mengubah atau menggabungkan branch `main` selama pengembangan MyPay.