# Product Requirements Document (PRD)
## Sistem Informasi Penjualan UMKM Berbasis Web

**Versi:** 1.0  
**Status:** Baseline rancangan  
**Target:** Proyek Pemrograman Web, Informatika Semester 5

## 1. Ringkasan

Sistem Informasi Penjualan UMKM adalah aplikasi web untuk mendukung penjualan produk secara online dan pengelolaan operasional toko oleh admin. Pelanggan dapat melihat katalog, mengelola keranjang, melakukan checkout, membayar melalui transfer bank manual, memantau pesanan, dan memberikan ulasan. Admin mengelola produk, stok, pelanggan, pesanan, pembayaran, pengiriman, dan laporan.

Sistem dirancang sebagai aplikasi monolitik terpisah frontend-backend: React sebagai frontend dan Ruby on Rails API sebagai backend. SQLite digunakan pada tahap awal dengan batas operasional satu backend instance.

## 2. Latar belakang dan masalah

UMKM membutuhkan proses penjualan yang lebih terstruktur daripada pencatatan manual atau komunikasi pesanan melalui pesan pribadi. Risiko proses manual meliputi kesalahan pencatatan stok, ketidaksesuaian harga, pesanan terlewat, bukti pembayaran sulit ditelusuri, dan laporan penjualan yang tidak konsisten.

Sistem ini menyediakan satu sumber data terpusat untuk katalog, transaksi, pembayaran, stok, dan pengiriman.

## 3. Tujuan

1. Menyediakan katalog produk yang dapat diakses pelanggan.
2. Memungkinkan pelanggan melakukan pemesanan online.
3. Menjaga konsistensi harga, stok, dan transaksi.
4. Memfasilitasi verifikasi pembayaran transfer manual.
5. Memudahkan admin memproses pesanan dan pengiriman.
6. Menyediakan laporan operasional dan penjualan.
7. Menerapkan keamanan, otorisasi, audit, dan perlindungan data sejak awal.

## 4. Ruang lingkup

### 4.1 MVP — fitur inti

1. Produk dan kategori.
2. Pelanggan dan alamat.
3. Keranjang dan checkout.
4. Pesanan.
5. Pembayaran transfer manual dan verifikasi bukti.
6. Pengiriman manual.
7. Pengelolaan stok dasar dan histori pergerakan.
8. Dashboard dan laporan dasar.
9. Autentikasi, otorisasi, dan pengelolaan akun.

### 4.2 Fitur pengembangan setelah alur inti stabil

1. Manajemen stok lanjutan.
2. Voucher dan diskon.
3. Wishlist/produk favorit.
4. Ulasan dan rating.
5. Notifikasi sistem.
6. Dashboard analitik lanjutan.
7. Peningkatan ekspor laporan.

Fitur lanjutan tidak boleh menghambat penyelesaian alur transaksi inti. Penerapan dilakukan bertahap mengikuti `DEVELOPMENT_PLAN.md`.

### 4.3 Di luar MVP

- Payment gateway.
- Cash on Delivery (COD).
- Integrasi API kurir atau pelacakan otomatis.
- Multi-vendor atau multi-toko.
- Multi-warehouse.
- Aplikasi mobile native.
- Microservices dan infrastruktur terdistribusi.
- Multi-instance backend dengan SQLite.

## 5. Aktor dan hak akses

### Customer
- Melihat katalog dan detail produk.
- Mendaftar, login, logout, dan mengelola profil.
- Mengelola alamat sendiri.
- Mengelola keranjang sendiri.
- Checkout dan melihat pesanan sendiri.
- Mengunggah bukti transfer untuk pesanan sendiri.
- Mengajukan pembatalan sesuai ketentuan.
- Melihat informasi pengiriman.
- Mengelola wishlist, ulasan, dan notifikasi sesuai kelayakan.

### Admin
- Mengelola produk, kategori, dan stok.
- Melihat dan mengelola pelanggan sesuai kewenangan.
- Memproses pesanan.
- Memeriksa bukti pembayaran dan memverifikasi pembayaran.
- Menyetujui atau menolak permintaan pembatalan.
- Mengelola refund manual.
- Mengelola metode pengiriman dan shipment.
- Mengelola voucher, ulasan, dan pengaturan toko. Admin tidak memiliki inbox global untuk notifikasi customer.
- Melihat laporan dan mengekspor data sesuai izin.

Registrasi publik hanya boleh menghasilkan role `customer`. Role admin tidak boleh dapat ditetapkan melalui payload registrasi publik.

## 6. Alur bisnis utama

### 6.1 Katalog dan keranjang
1. Pelanggan membuka katalog.
2. Backend hanya menampilkan produk aktif.
3. Pelanggan memasukkan produk ke keranjang.
4. Keranjang menampilkan harga indikatif; harga final selalu dihitung ulang oleh backend saat checkout.

### 6.2 Checkout
1. Pelanggan memilih alamat dan metode pengiriman.
2. Backend memvalidasi kepemilikan alamat dan produk.
3. Backend mengambil harga terbaru dari database.
4. Backend menghitung subtotal, diskon, ongkir, dan total.
5. Backend memeriksa stok tersedia.
6. Dalam transaksi atomik, sistem membuat order, order items, payment, dan reservasi stok. Jika voucher digunakan, transaksi yang sama juga membuat redemption `reserved`; implementasi M10-03B memvalidasi kuota dan menyimpan snapshot voucher dalam transaksi checkout.
7. Sistem menetapkan batas pembayaran 12 jam.
8. Idempotency key mencegah order duplikat akibat retry.

### 6.3 Pembayaran
1. Pelanggan melakukan transfer di luar sistem ke rekening toko.
2. Pelanggan mengunggah bukti transfer sebelum tenggat.
3. Bukti disimpan secara privat dan status pembayaran menjadi `waiting_verification`.
4. Admin memeriksa bukti dan mencocokkan dana melalui kanal perbankan di luar aplikasi.
5. Jika valid, admin menyetujui pembayaran.
6. Jika tidak valid, admin menolak dengan alasan; pengajuan ulang hanya diperbolehkan selama aturan tenggat masih mengizinkan.

Tenggat unggah bukti adalah 12 jam sejak checkout dan tidak diperpanjang oleh penolakan. Bukti yang diunggah sebelum tenggat mengubah payment menjadi `waiting_verification` dan mempertahankan reservasi stok serta voucher selama bukti masih menunggu pemeriksaan, meski tenggat telah lewat. Admin tetap dapat menyetujui bukti tepat waktu setelah tenggat selama payment belum ditolak, kedaluwarsa, atau dibatalkan. Jika bukti ditolak sebelum tenggat, pelanggan boleh mengunggah ulang hanya selama sisa tenggat awal. Jika bukti ditolak setelah tenggat, proof menjadi `rejected`, payment menjadi `expired`, order menjadi `cancelled`, dan reservasi stok serta voucher (jika ada) dilepas secara atomik. Bukti yang belum diperiksa tidak otomatis ditolak atau dilepas. File bukti bukan bukti pembayaran berhasil; hanya approval admin yang berwenang mengubah payment menjadi `paid`.

Untuk penolakan setelah tenggat, perubahan proof/payment/order, pelepasan reservasi stok, pelepasan voucher redemption bila ada, PaymentVerificationEvent, dan AuditLog merupakan satu unit transaksi: semuanya commit bersama atau rollback bersama. Approval, rejection, expiry, dan cancellation yang bersamaan harus memeriksa state terkini dalam transaksi dan hanya satu transisi yang boleh menang. Implementasi harus memakai strategi transaksi/serialisasi yang didukung SQLite dan adapter Rails proyek; detail teknik serta penanganan busy/locked harus dibuktikan lewat test, bukan diasumsikan sebagai row-level locking.

Status implementasi backend (M10-02A): **Implemented**. Upload bukti menggunakan waktu server dan pemeriksaan tenggat dilakukan dalam transaksi. Bukti tepat waktu yang masih menunggu pemeriksaan tidak otomatis kedaluwarsa; rejection setelah tenggat mengakhiri payment/order serta melepas reservasi stok dan redemption bila ada. Perubahan status, pelepasan, PaymentVerificationEvent, dan AuditLog berada dalam transaksi yang sama. Approval, rejection, expiry, dan cancellation memeriksa state terkini dengan transaksi yang diserialisasi oleh adapter SQLite.

Risiko yang masih terbuka: penulisan file bukti ke filesystem mendahului penyimpanan record database sehingga rollback dapat meninggalkan file privat yatim. SQLite lock yang melewati busy timeout 5 detik dapat menggagalkan request/job; belum ada retry generik. Pengujian interleaving tidak mencakup semua kemungkinan kegagalan lock dan belum menghitung AuditLog pada setiap interleaving.

Bukti transfer yang diunggah bukan bukti dana telah diterima. Hanya verifikasi admin yang berwenang yang dapat mengesahkan pembayaran.

### 6.4 Stok
- Stok tersedia = `stock_on_hand - reserved_stock`.
- Reservasi dibuat saat checkout.
- Reservasi normal berlaku 12 jam.
- Jika bukti pembayaran diajukan sebelum tenggat, reservasi dipertahankan selama pemeriksaan admin.
- Pembayaran disetujui: reservasi dikonversi dan stok fisik dikurangi.
- Order kedaluwarsa atau pembatalan disetujui: reservasi dilepas.
- Semua perubahan stok dicatat.

Tenggat pelanggan untuk mengunggah bukti berbeda dari waktu pemeriksaan admin: upload tepat waktu tetap dapat diperiksa setelah tenggat. Payment `paid` adalah hasil approval dana oleh admin, bukan semata-mata status file atau lewatnya waktu, dan tidak boleh kembali menjadi `rejected` atau `expired`. Approval, rejection, expiry, dan cancellation harus memeriksa status terkini di dalam transaksi; perubahan status payment/order dan pelepasan/konversi reservasi terkait harus atomik dan tidak boleh terjadi dua kali.

#### Manajemen stok lanjutan admin
- Perubahan stok fisik melalui `PATCH /admin/products/:id` wajib menyertakan `expected_stock_on_hand` dari nilai yang dilihat admin. Backend membandingkannya dengan stok terkini di dalam transaksi; nilai yang sudah stale menghasilkan HTTP 409 `STOCK_UPDATE_CONFLICT` tanpa mengubah produk atau membuat movement. Compare-and-set tetap digunakan untuk melindungi perubahan bersamaan.
- Jika nilai stok fisik benar-benar berubah, admin wajib memberi alasan. Alasan di-trim dan dicatat pada `inventory_movements.notes` bersama aktor, delta bertanda, stok sebelum/sesudah, tipe movement, dan waktu. Perubahan nol tidak membuat movement atau memerlukan alasan. Perubahan atribut produk lain tidak memerlukan alasan stok.
- Endpoint admin read-only `GET /admin/inventory-movements` menyediakan riwayat dengan pagination serta filter produk, tipe movement, dan rentang tanggal inklusif kalender WITA. Filter tanggal memakai batas UTC half-open dan batas periode `ReportingPeriod` maksimal 366 hari. Reservation movements tetap ditampilkan sebagai aktivitas reservation, bukan stok fisik masuk/keluar.
- `reserved_stock` tidak dapat diubah melalui endpoint produk. Reservation dan lifecycle checkout/pembayaran tetap menjadi tanggung jawab alur transaksi yang sudah ada.
- Status delivery Advanced Inventory: **Implemented**. Backend, API, form produk, dan halaman Riwayat Stok tersedia; perilaku perubahan stok, penanganan stale-write, filter/pagination riwayat, error/loading state, dan race request frontend memiliki pengujian otomatis.

### 6.4.1 Voucher (M10; Admin CRUD/customer preview M10-03A dan checkout M10-03B Implemented)

- Voucher mendukung diskon `fixed` dan `percentage`; nilai diskon harus lebih besar dari nol dan persentase maksimal 100%.
- Minimum pembelian dihitung dari subtotal produk sebelum diskon, tidak termasuk ongkos kirim. Diskon persentase dibulatkan ke bawah ke rupiah bulat. Diskon fixed tidak boleh melebihi subtotal produk. `maximum_discount` hanya membatasi diskon persentase; nilai `0` berarti tanpa batas untuk persentase dan tidak digunakan untuk diskon fixed.
- Satu order hanya memakai satu voucher. Voucher berlaku untuk seluruh produk aktif yang memenuhi ketentuan; pembatasan produk/kategori belum didukung.
- Kode di-trim dan diubah menjadi uppercase sebelum pencarian/penyimpanan; keunikan berlaku setelah normalisasi. Admin dapat menonaktifkan voucher. Voucher yang pernah digunakan tidak dihapus secara fisik.
- `usage_limit = 0` dan `per_user_limit = 0` berarti tidak terbatas. Kuota menghitung redemption `reserved` dan `used`; `released` tidak dihitung.
- `starts_at` inklusif dan `expires_at` eksklusif. Nilai kosong berarti tidak ada batas waktu pada sisi tersebut.
- Validasi awal voucher hanya memberi estimasi dan tidak menahan kuota. Checkout memvalidasi ulang secara otoritatif; kuota diperiksa dan redemption `reserved` dibuat atomik dengan order dan reservasi stok. Pemeriksaan kuota harus terserialisasi terhadap checkout bersamaan, termasuk pada SQLite single-writer.
- Checkout menyimpan kode voucher dan nominal diskon pada snapshot order. Perubahan atau penonaktifan voucher setelah checkout tidak mengubah order yang sudah dibuat. Persetujuan pembayaran tidak menghitung ulang diskon.
- Saat pembayaran disetujui, redemption menjadi `used` atomik bersama approval. Jika order kedaluwarsa atau pembatalan disetujui sebelum approval, redemption menjadi `released` atomik bersama pelepasan stok. Pembatalan yang ditolak tidak mengubah redemption. Refund setelah redemption `used` tidak mengembalikan kuota pada MVP.
- Aturan bisnis di atas merupakan kontrak M10. Admin CRUD dan customer preview berstatus **Implemented (M10-03A)**. Integrasi checkout juga **Implemented (M10-03B)**: backend menormalisasi kode, memvalidasi kuota secara otoritatif di transaksi, membuat redemption `reserved`, menyimpan snapshot order, mengubah redemption menjadi `used` saat approval, dan melepasnya melalui lifecycle expiry/cancellation yang berlaku.

### 6.4.2 Wishlist (M10)

- Setiap customer memiliki satu wishlist. Row wishlist dibuat atomik pada penambahan produk pertama; membaca wishlist yang belum memiliki row mengembalikan daftar kosong tanpa membuat row.
- Customer dapat melihat wishlist sendiri, menambahkan produk, dan menghapus item sendiri. API tidak menerima `user_id` atau `wishlist_id` dari client dan tidak menyediakan akses admin, clear-all, sharing, atau notifikasi harga/stok.
- Produk inactive tidak dapat ditambahkan. Jika produk yang sudah disimpan menjadi inactive, item tetap ada, ditandai tidak tersedia, dan dapat dihapus.
- Penambahan produk yang sama bersifat idempotent dan tidak membuat item duplikat. Tidak ada batas jumlah item khusus pada MVP.
- Nama, gambar, harga, dan stok mengikuti data katalog terkini. Wishlist tidak menyimpan snapshot transaksi, tidak mereservasi stok, dan tidak menjamin ketersediaan produk.
- Status delivery Wishlist: **Implemented (M10)**. API customer dan halaman Wishlist tersedia; akses item dibatasi pada customer pemilik.

### 6.4.3 Reviews (M10)

- Customer hanya dapat mengulas item pesanan miliknya yang berstatus completed dan memiliki payment `paid` dengan `verified_at` terisi. Satu review per order item; pembelian ulang menghasilkan item yang dapat diulas secara terpisah.
- Rating wajib integer 1–5. Komentar teks biasa opsional dengan panjang maksimal 2.000 karakter; foto tidak didukung.
- Review baru langsung visible. Customer dapat mengubah rating dan komentar pada review miliknya yang masih visible; review tidak dihapus. Review yang sudah ada tetap ada dan dihitung bila visible walaupun payment kemudian menjadi refunded.
- Admin dapat menyembunyikan atau menampilkan kembali review dengan alasan wajib yang dicatat di AuditLog. Tidak ada hard-delete.
- Halaman publik produk hanya memuat review visible untuk produk dan kategori aktif. Review produk nonaktif tidak dipublikasikan; review tetap tersimpan dan dapat terlihat kembali bila produk diaktifkan. Review dari akun customer yang tidak aktif tetap dihitung bila visible, dengan identitas publik anonim.
- Aggregate rating dan jumlah review dihitung dari review visible produk aktif. Customer dibatasi maksimal 5 review baru per jam; edit review tidak memakai kuota pembuatan.
- Status delivery Reviews: **Implemented (M10 Reviews)**. Route, backend authorization, halaman publik/customer/admin, dan test terkait tersedia.

### 6.4.4 Notifications (M10)

- MVP hanya menyediakan notifikasi in-app kepada customer pemilik transaksi. Email, WhatsApp, SMS, push notification, dan inbox admin global tidak termasuk.
- Notifikasi customer dibuat untuk tujuh event: order berhasil dibuat, payment disetujui, payment ditolak, payment kedaluwarsa, order dibatalkan, order dikirim, dan order selesai. Upload bukti pembayaran, voucher redemption, review dibuat/dimoderasi, serta perubahan status internal yang tidak bermakna tidak menghasilkan notifikasi.
- Notifikasi hanya dibuat dari transisi bisnis yang berhasil, bukan dari pemanggilan endpoint. Transisi expiry yang sekaligus mengubah payment menjadi `expired` dan order menjadi `cancelled` menghasilkan satu notifikasi `payment_expired` yang menjelaskan akibatnya; tidak dibuat notifikasi `order_cancelled` kedua untuk transisi yang sama. Penolakan bukti yang membuat payment kedaluwarsa diberitahukan sebagai `payment_expired`; `payment_rejected` dipakai saat payment benar-benar berstatus `rejected`. Persetujuan cancellation yang membuat order `cancelled` menghasilkan `order_cancelled`.
- Maksimal satu notifikasi per customer dan event bisnis. Penolakan payment yang sah dan terjadi kembali setelah upload ulang merupakan transisi baru dan dapat menghasilkan notifikasi baru.
- Notification, transisi bisnis, dan AuditLog/event bisnis terkait disimpan dalam transaksi database yang sama. Jika insert notification gagal, seluruh transisi bisnis terkait rollback. Notifikasi bukan AuditLog dan tidak menggantikan bukti transaksi.
- Tipe dibatasi pada `order_created`, `payment_approved`, `payment_rejected`, `payment_expired`, `order_cancelled`, `order_shipped`, dan `order_completed`. `title` dan `message` adalah teks biasa; data navigasi hanya berisi `order_id` yang diturunkan server dari transaksi. Tidak ada password, token, informasi rekening, bukti transfer, atau PII yang tidak diperlukan.
- Customer dapat melihat daftar notifikasi, jumlah unread, dan menandai satu/semua notifikasi sebagai read. Read bersifat satu arah dan idempotent; waktu dicatat server. Customer tidak dapat mengubah recipient, event/type, isi, status bisnis, atau menghapus notifikasi. Tidak ada penghapusan otomatis pada MVP; kebijakan retensi jangka panjang ditentukan terpisah. Penghapusan akun tetap tunduk pada foreign key `RESTRICT` dan kebijakan akun yang ada.
- Status: backend event delivery dan API customer **Implemented (M10 Notifications backend)**; halaman/inbox frontend masih Planned. Kanal eksternal dan admin inbox tidak termasuk cakupan.

### 6.5 Pengiriman dan penyelesaian

- Admin mengemas pesanan dan memperbarui shipment.
- Metode awal: Reguler dan Express.
- Pengelolaan pengiriman dan nomor pelacakan dilakukan manual.
- Ketika benar-benar dikirim, `shipped_at` dicatat.
- Order dapat otomatis selesai tujuh hari setelah `shipped_at` jika masih berstatus shipped dan tidak ada laporan/sengketa aktif yang tercatat.
- Fitur dispute/sengketa **tidak termasuk dalam MVP**. Auto-completion tidak memiliki exception handling untuk sengketa. Pesanan yang sedang disengketakan tidak dapat ditahan melalui mekanisme dispute yang belum tersedia. Evaluasi fitur dispute dilakukan pada milestone berikutnya.

**Catatan:** fitur laporan/sengketa harus tersedia dan didefinisikan sebelum pengecualian sengketa pada auto-completion diklaim telah bekerja. Jika belum tersedia, jangan mengklaim sistem mampu mendeteksi sengketa.

### 6.6 Pembatalan dan refund
- Customer mengajukan cancellation request sebelum pesanan diproses.
- Admin menyetujui atau menolak.
- Order menjadi `cancelled` hanya setelah pembatalan disetujui atau kedaluwarsa sesuai aturan.
- Reservasi stok dan voucher dilepas secara konsisten.
- Refund hanya dikelola admin dan hanya dapat dibuat untuk payment berstatus `paid`; customer tidak dapat membuat atau melihat detail refund melalui API MVP.
- Refund dapat sebagian atau penuh. Jumlah refund berstatus `pending` dan `processed` untuk payment yang sama tidak boleh melebihi jumlah payment yang dananya telah diterima. Refund `rejected` tidak mengurangi batas; pengajuan berikutnya menggunakan record baru.
- Transfer dana dilakukan manual di luar aplikasi. Refund berstatus `processed` hanya setelah admin mengonfirmasi dana benar-benar dikembalikan dan mencatat `reference_number`; kegagalan transfer membiarkan record `pending` sampai admin menyelesaikannya atau menolaknya dengan catatan.
- Status payment tetap `paid` selama pengembalian belum penuh dan menjadi `refunded` hanya ketika total refund berstatus `processed` mencapai jumlah payment. Status refund yang sah adalah `pending`, `processed`, dan `rejected`; pemrosesan/penolakan hanya berlaku pada refund `pending`.
- Pembuatan, pemrosesan, dan penolakan refund dicatat dalam AuditLog. Refund tidak mengubah status order atau stok secara otomatis.
- Barang yang telah dikirim tidak otomatis menambah stok ketika refund dilakukan. Pengembalian stok memerlukan proses retur dan verifikasi barang tersendiri.

### 6.7 Dashboard dan laporan dasar M9

- Timezone bisnis untuk kalender laporan adalah `Asia/Makassar` (WITA, UTC+08:00), dan sudah diterapkan sebagai business timezone Rails. ActiveRecord tetap menyimpan timestamp dalam UTC; filter tanggal dikonversi dari batas kalender WITA ke timestamp UTC.
- Periode cepat adalah hari ini, 7 hari kalender terakhir termasuk hari ini, dan 30 hari kalender terakhir termasuk hari ini. Rentang khusus memakai tanggal awal dan akhir inklusif, maksimal 366 hari kalender. Query memakai interval `[awal hari from, awal hari setelah to)` dalam WITA. Respons dan ekspor menyatakan timezone yang digunakan.
- Jumlah order dibuat memakai `orders.created_at`. Laporan order menampilkan status terkini; histori status order pada tanggal lampau tidak termasuk M9.
- Pembayaran terverifikasi dihitung dari payment yang pernah berhasil diverifikasi dan berstatus `paid` atau `refunded`, berdasarkan `payments.verified_at`. `verified_at` saja tidak cukup karena payment yang ditolak juga dapat memiliki timestamp tersebut.
- Refund yang mengurangi penerimaan hanya refund berstatus `processed`, berdasarkan `refunds.processed_at`. Refund `pending` dan `rejected` tidak mengurangi penerimaan. Laporan refund per periode dapat bernilai negatif jika refund yang diproses pada periode itu melebihi penerimaan pada periode yang sama; ini bukan kesalahan perhitungan.
- Penerimaan bersih = total payment terverifikasi dikurangi total refund `processed`. Nilai payment mencakup subtotal, diskon, dan ongkir sesuai total order. Metrik disebut **Penerimaan Bersih**, bukan pendapatan produk. Refund tidak dialokasikan ke produk atau ongkir.
- Sales Report M9-04 adalah endpoint JSON admin-only dengan parameter wajib `from` dan `to` berformat `YYYY-MM-DD`, serta `group_by=day|month` dengan default `day`. Nilai `group_by` lain ditolak dengan HTTP 422 dan error laporan yang sesuai.
- Pengelompokan Sales Report memakai kalender WITA. Order dikelompokkan berdasarkan `orders.created_at`; payment terverifikasi dan item produk berdasarkan `payments.verified_at`; refund berdasarkan `refunds.processed_at`. Setiap metrik mempertahankan timestamp sumbernya sendiri.
- Sales Report memisahkan `orders_count`, `products_quantity`, `product_gross_amount`, `verified_payment_amount`, `processed_refund_amount`, dan `net_receipts_amount`. Nilai produk adalah subtotal bruto tanpa ongkir; payment mencakup ongkir; refund tidak dialokasikan ke produk atau ongkir. `net_receipts_amount` = `verified_payment_amount - processed_refund_amount`.
- Response Sales Report memiliki `totals` untuk seluruh periode dan `series` untuk bucket `day` (`YYYY-MM-DD`) atau `month` (`YYYY-MM`). Total dihitung independen menurut timestamp masing-masing metrik. Semua bucket yang beririsan dengan rentang harus hadir, kronologis, tanpa bucket di luar periode, dan bernilai numerik nol jika tidak ada aktivitas.
- M9-04 menyediakan Sales Report dalam JSON saja; ekspor CSV bukan bagian dari endpoint Sales Report tersebut. Basic CSV Export tersedia sebagai M9-07 dengan cakupan sesuai kontrak `docs/API_DOCUMENTATION.md`. Peningkatan ekspor di luar cakupan dasar dapat menjadi pekerjaan berikutnya.
- Laporan produk menghitung kuantitas dan subtotal item dari order dengan payment yang pernah terverifikasi (`paid` atau `refunded`). Nilai bruto item dan total refund ditampilkan terpisah; angka produk bukan penerimaan bersih dan refund tidak dialokasikan ke produk tertentu.
- Dashboard dasar menampilkan jumlah order dibuat, total payment terverifikasi, total refund diproses, penerimaan bersih, kuantitas dan nilai bruto produk terjual, serta snapshot stok fisik, reserved, dan tersedia.
- `stock_on_hand` adalah stok fisik; `reserved_stock` adalah stok yang dicadangkan; stok tersedia = `stock_on_hand - reserved_stock`. Pergerakan fisik memakai `stock_in` dan `stock_out`. `reservation` dan `reservation_release` bukan stock-in/out, bukan penjualan, dan bukan perubahan stok fisik. Snapshot stok menunjukkan kondisi saat laporan diakses, bukan histori tanggal lampau.
- Agregasi payment dan refund dilakukan terpisah sebelum digabung dengan order items untuk mencegah double counting.
- Ekspor CSV hanya untuk admin dan hanya memuat data laporan yang diperlukan. Nama, email, nomor telepon, alamat pelanggan, bukti pembayaran, dan referensi transfer tidak diekspor. Nilai rupiah berupa integer; timestamp ISO 8601 dengan zona waktu jelas; CSV memakai quoting standar dan BOM UTF-8. Teks yang diawali `=`, `+`, `-`, `@`, tab, atau karakter baris baru dinetralkan untuk mencegah formula injection.

### 6.8 Advanced analytics and report UI (M10 — backend CLOSED — PASS WITH NOTES; UI Implemented)

- Advanced Analytics membandingkan rentang tanggal pilihan dengan rentang kalender tepat sebelumnya yang memiliki jumlah hari kalender sama. Untuk pilihan `from`–`to` sepanjang N hari, periode pembanding berakhir pada hari sebelum `from` dan dimulai N-1 hari sebelumnya. Validasi pilihan periode dan batas query mengikuti `ReportingPeriod`, kalender WITA, tanggal inklusif, batas maksimum 366 hari, dan interval UTC half-open.
- Perbandingan memakai metrik, sumber timestamp, dan granularitas/bucket M9 yang sama; tidak mengubah definisi M9. Untuk setiap metrik, tampilkan nilai periode berjalan, nilai pembanding, delta absolut (berjalan dikurangi pembanding), dan delta persentase `(berjalan - pembanding) / pembanding × 100` bila nilai pembanding positif. Jika nilai pembanding nol atau negatif, delta persentase tidak tersedia (`null`), sementara delta absolut tetap ditampilkan.
- Metrik penerimaan tetap menggunakan payment `paid`/`refunded` berdasarkan `verified_at`, dikurangi refund `processed` berdasarkan `processed_at`. Nilainya disebut penerimaan bersih, bukan profit, margin, atau pendapatan akuntansi. Payment mencakup ongkir; refund tidak dialokasikan ke produk/ongkir. Tidak ada definisi metrik finansial baru.
- Di luar cakupan M10 ini: threshold produk terjual rendah, profit/margin, rekonstruksi histori status payment/order, prediksi/forecast, profiling pelanggan atau analitik PII, serta metrik pembatalan/expiry yang belum memiliki definisi tanggal kejadian. Status order pada laporan tetap status terkini untuk cohort periode pembuatan order, bukan histori transisi. Payments Report terpisah tetap Deferred.
- Integrasi UI admin M10 telah Implemented untuk menghubungkan Dashboard ke data M9 (menghilangkan angka contoh statis), menyediakan tampilan perbandingan analitik, halaman laporan yang sudah tersedia, dan akses ekspor CSV yang ada, beserta loading, empty, error, dan validasi tanggal. Tidak ada analytics UI customer; backend tetap wajib menegakkan admin authorization.
- Advanced Report Export M10 terbatas pada integrasi UI untuk CSV yang sudah tersedia bagi Sales, Orders, dan Products, dengan service laporan yang sama, `ReportingPeriod`, batas 10.000 baris, BOM UTF-8, dan perlindungan formula yang berlaku. XLSX/PDF, ekspor async/background, batas lebih tinggi, ekspor tanpa periode, serta ekspor Payments/Inventory tidak termasuk tanpa keputusan terpisah.
- Endpoint backend perbandingan totals Advanced Analytics **CLOSED — PASS WITH NOTES**. Integrasi UI dashboard/laporan dan ekspor CSV (Sales, Orders, Products) telah **Implemented** dengan catatan non-blocking yang terdokumentasi (keterbatasan snapshot SQLite lintas query pada backend Analytics dan risiko XSS `localStorage` JWT di frontend); Payments Report tetap **Deferred**.

## 7. Aturan status

### Order
- `awaiting_payment`
- `processing`
- `shipped`
- `completed`
- `cancelled`

### Payment
- `pending`
- `waiting_verification`
- `paid`
- `rejected`
- `expired`
- `refunded`

### Payment proof
- `submitted`
- `approved`
- `rejected`

### Shipment
- `not_shipped`
- `packed`
- `shipped`
- `delivered`

### Cancellation request
- `pending`
- `approved`
- `rejected`

### Refund
- `pending`
- `processed`
- `rejected`

### Inventory reservation
- `reserved`
- `converted`
- `released`

Status setiap entitas dipisahkan. Status tidak boleh diubah bebas melalui endpoint generik.

## 8. Kebutuhan fungsional

- FR-01: sistem menyediakan registrasi dan login.
- FR-02: sistem menerapkan role admin dan customer.
- FR-03: customer dapat melihat produk dan kategori aktif.
- FR-04: customer dapat mengelola keranjang sendiri.
- FR-05: customer dapat checkout dengan alamat dan metode pengiriman.
- FR-06: backend menghitung harga, diskon, ongkir, dan total.
- FR-07: sistem membuat reservasi stok saat checkout.
- FR-08: sistem menerima bukti transfer secara privat.
- FR-09: admin dapat memverifikasi atau menolak pembayaran.
- FR-10: customer dapat melihat status pesanan sendiri.
- FR-11: customer dapat mengajukan pembatalan sesuai aturan.
- FR-12: admin dapat memproses pembatalan dan refund manual.
- FR-13: admin dapat mengelola pengiriman.
- FR-14: sistem mencatat pergerakan stok.
- FR-15: admin dapat melihat laporan.
- FR-16: fitur lanjutan dapat diaktifkan secara bertahap.
- FR-17: tindakan sensitif dicatat dalam audit log.

## 9. Kebutuhan nonfungsional

### Keamanan
- Authentication dan authorization backend.
- Ownership check untuk resource customer.
- Password hashing yang kuat.
- JWT Bearer Token melalui header `Authorization: Bearer <token>`.
- Autentikasi API saat ini menggunakan JWT Bearer pada header `Authorization` tanpa cookie sebagai kredensial, sehingga risiko CSRF berbasis pengiriman kredensial cookie tidak berlaku pada alur ini. Hal ini bukan klaim bahwa semua penggunaan JWT bebas dari CSRF; risiko XSS yang dapat mencuri token dari `localStorage` tetap harus dimitigasi.
- CORS allowlist.
- Rate limiting.
- Validasi input dan file.
- Private storage bukti transfer.
- Audit log tanpa secret.
- Secret tidak disimpan di repository.

### Integritas
- Foreign key dan constraint database.
- Transaksi atomik untuk checkout dan pembayaran.
- Idempotency untuk operasi yang dapat diulang.
- Proteksi overselling.
- Validasi state transition.
- Scheduled job idempotent.

### Kinerja dan skalabilitas
- Target performa ditentukan dan diukur melalui pengujian.
- SQLite hanya untuk satu backend instance pada tahap awal.
- PostgreSQL dievaluasi jika concurrency write atau kebutuhan multi-instance meningkat.
- Jangan mengklaim kapasitas tanpa benchmark.

### Usability
- Responsive.
- Loading, empty, error, dan success state.
- Form memiliki label dan validasi jelas.
- Aksesibilitas keyboard dan kontras warna diperhatikan.

## 10. Kriteria penerimaan utama

- Customer tidak dapat membaca order customer lain.
- Customer tidak dapat mengakses fungsi admin.
- Harga dari browser tidak dapat memanipulasi total.
- Checkout retry tidak membuat order duplikat.
- Checkout bersamaan tidak menyebabkan overselling.
- Bukti transfer tidak otomatis dianggap pembayaran.
- Pembayaran tidak dapat diverifikasi dua kali.
- Reservasi tidak dilepas atau dikonversi dua kali.
- Jumlah refund `pending` + `processed` tidak melebihi dana payment yang diterima; refund `rejected` tidak mengurangi batas.
- Payment menjadi `refunded` hanya setelah refund `processed` mencapai seluruh jumlah payment.
- Bukti pembayaran tidak dapat diakses publik.
- Scheduled job aman dijalankan berulang.
- Laporan membedakan pembayaran terverifikasi, refund, dan penerimaan bersih sesuai aturan M9.

## 11. Asumsi dan keputusan yang perlu dikonfirmasi

Sebelum produksi, tetapkan:
1. Identitas toko, rekening tujuan, dan instruksi transfer final.
2. SLA operasional admin untuk verifikasi bukti pembayaran.
3. Kebijakan pengajuan ulang setelah bukti ditolak.
4. Kebijakan retur barang dan refund untuk barang yang sudah dikirim.
5. Apakah fitur laporan/sengketa pelanggan masuk scope.
6. Kebijakan retensi bukti transfer, audit log, dan data pelanggan.
7. Aturan biaya pengiriman dan estimasi waktu Reguler/Express.
8. Kebijakan pajak atau biaya tambahan jika memang berlaku.

### Keputusan owner yang telah disetujui (F05-06)

- **D1 Scheduler:** Solid Queue ditunda untuk MVP. `InventoryReservationExpiryJob` dan `OrderCompletionJob` dijalankan manual melalui `bin/rails runner`. Aktivasi scheduler dievaluasi kembali pada tahap pre-production.
- **D2 IP/User-Agent retention:** Retensi IP address dan user-agent adalah 90 hari. Setelah periode tersebut, data dihapus atau dianonimkan.
- **D3 Trusted proxy:** Jangan mempercayai `X-Forwarded-For` secara default. Trusted proxy hanya dikonfigurasi setelah alamat proxy production diketahui dan diverifikasi.
- **D4 Production logging:** `RAILS_LOG_LEVEL=info` atau lebih tinggi untuk production normal. Hindari `debug` di production. `filter_parameters` tidak dianggap sebagai perlindungan SQL bind values.
- **D5 AuditLog protection:** Model-level protection diterima untuk MVP. Bulk operations dan raw SQL dapat melewati perlindungan tersebut. Database trigger ditunda untuk evaluasi hardening berikutnya.
- **D6 auth_sessions:** Ditandai deferred, bukan bagian dari implementasi MVP. `jwt_revocations` merupakan mekanisme pencabutan JWT aktual.
- **D7 Data retention policy:** IP address/user-agent 90 hari; bukti pembayaran 1 tahun setelah transaksi selesai; audit log transaksi 2 tahun; data pelanggan selama akun aktif. Periode ini kebijakan awal proyek yang harus ditinjau terhadap regulasi dan kebutuhan bisnis sebelum production — tidak diklaim sebagai kepastian kepatuhan hukum.
- **D8 Dispute:** Fitur dispute tidak termasuk MVP. Auto-completion belum memiliki dispute exception handling.
- **D9 Deployment topology:** Target deployment single-host. SQLite menggunakan persistent local storage. Tidak menggunakan shared SQLite database untuk multi-host.
- **D10 JWT production secret:** Production wajib menggunakan secret minimal 32 byte melalui `JWT_SECRET` atau Rails credentials `jwt.secret`. Verifikasi konfigurasi sebelum deployment.

Jangan mengarang nilai atau kebijakan tersebut selama implementasi.
