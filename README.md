# BMKG Weather

Bar widget Omarchy yang menampilkan cuaca terkini dan prakiraan 3 hari dari
[BMKG](https://www.bmkg.go.id) untuk satu kode wilayah ADM4 (kelurahan/desa).

![Pratinjau widget](preview.png)

Bar menampilkan suhu dan kondisi, mis. `24°C Hujan Ringan`. Klik kiri membuka
panel detail: suhu, waktu prakiraan, kelembapan, angin, lokasi, dan prakiraan
3 hari. Tooltip menampilkan lokasi yang cocok dengan kode wilayah.

Bahasa mengikuti pengaturan Omarchy: dengan bahasa Indonesia tampil
`Berawan`/`Kelembapan`/`Hari ini`, dengan bahasa Inggris tampil
`Mostly Cloudy`/`Humidity`/`Today` (deskripsi dari field `weather_desc_en`
BMKG). Jika `~/.config/omarchy/language` tidak ada, shell memakai Inggris.

## Pasang

Plugin ini hanya butuh `curl`; tidak ada build step.

```bash
omarchy plugin add https://github.com/tigefa4u/omarchy-bmkg-weather.git --enable
omarchy restart shell
```

`omarchy plugin add` menyalin plugin ke `~/.config/omarchy/plugins/bmkg.weather`,
memvalidasi manifest, lalu `--enable` menempatkannya di bar (bagian `centerEnd`
sesuai `defaultSection`). Untuk pengembangan dari checkout lokal, tautkan repo
ini ke `~/.config/omarchy/plugins/bmkg.weather` dengan symlink lalu jalankan
`omarchy plugin validate .` dan `omarchy restart shell`.

**Restart the shell after a fresh install.** Saving a file in a plugin the shell
has already loaded reloads it, but a newly installed plugin directory is only
picked up on the next shell start — until then the bar can keep running the
previous (or no) widget even though `omarchy plugin list` already shows it.

## Atur wilayah

Kode wilayah ADM4 bawaan adalah `33.07.04.2006` (Ngasinan, Kaliwiro, Wonosobo).
Ganti per widget lewat `shell.json`:

```json
{ "id": "bmkg.weather", "adm4": "31.71.03.1001" }
```

atau lewat pengaturan widget di Omarchy. Cari kode ADM4 di
[bmkg.go.id](https://www.bmkg.go.id/cuaca/prakiraan-cuaca) — kode ini adalah
level IV (desa/kelurahan), bukan kode pos.

## Pemakaian

| Aksi | Hasil |
|---|---|
| Klik kiri | Buka/tutup panel detail |
| Klik tengah | Muat ulang data sekarang |
| `R` saat panel terbuka | Muat ulang data |
| `Esc` | Tutup panel |

Data diambil ulang setiap 10 menit (agar angka di bar tetap segar walau panel
tertutup) dan saat panel dibuka bila data sudah lebih dari 5 menit. Jika
permintaan gagal, plugin mencoba ulang 3 kali dengan jeda 5/10/20 detik dan
tetap menampilkan data terakhir yang berhasil dimuat.

## Copot

```bash
omarchy plugin remove bmkg.weather
```

Perintah ini menonaktifkan widget dari bar lalu melepas symlink plugin. Jika
symlink dihapus manual, hapus juga entri `bmkg.weather` dari
`~/.config/omarchy/shell.json` lalu jalankan `omarchy restart shell`.

## API

```text
https://www.bmkg.go.id/publik/cuaca/{kode_adm4}
```

`data[].cuaca` berisi beberapa bucket harian, masing-masing berisi slot
prakiraan per 3 jam. `Model.js` meratakan bucket, memilih slot terdekat dengan
waktu sekarang, dan mengelompokkan slot menjadi 3 hari (min/max suhu serta
kondisi di sekitar tengah hari).

## Pengembangan

```bash
omarchy plugin validate .            # cek manifest
node tests/model.test.js             # tes parsing, tanpa Quickshell
omarchy restart shell                # muat ulang setelah edit
grep -in bmkg /run/user/1000/quickshell/by-id/<id>/log.log
omarchy agent look plugin . --out shot.png
```

Tidak ada package manager atau bundler. `manifest.json` dibaca langsung oleh
Quickshell. Semua teks panel ada di `i18n/` (`en.json`, `id.json`) dan dibaca
lewat `Commons.Translations`, jadi ikut bahasa Omarchy tanpa restart.

## Lisensi

MIT — lihat [LICENSE](LICENSE).
