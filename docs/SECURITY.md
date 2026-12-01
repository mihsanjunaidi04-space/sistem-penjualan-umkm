# SECURITY ARCHITECTURE & CYBERSECURITY REQUIREMENTS

**Versi:** 1.0  
**Project:** Sistem Informasi Penjualan UMKM

## 1. Tujuan

Keamanan merupakan persyaratan arsitektur sejak awal. Dokumen ini menetapkan aset, ancaman, kontrol, dan pengujian minimum. Tidak ada sistem yang dapat dinyatakan aman secara absolut; klaim harus didukung konfigurasi dan hasil pengujian aktual.

## 2. Prinsip

- Least privilege.
- Defense in depth.
- Secure by default.
- Fail securely.
- Validate on server.
- Minimize sensitive data.
- Auditability.
- Secure recovery.
- Privacy by design.

## 3. Aset yang dilindungi

- Akun, password, session, reset token.
- Data profil dan alamat.
- Order dan item.
- Payment dan bukti transfer.
- Rekening tujuan transfer.
- Harga, stok, voucher.
- Refund.
- Audit log.
- Database dan backup.
- Application secrets dan infrastructure credentials.

## 4. Threat model

Ancaman minimum:
- Brute force dan credential stuffing.
- Session hijacking.
- Broken access control, IDOR/BOLA.
- Privilege escalation.
- SQL injection.
- Stored/reflected XSS.
- CSRF.
- Malicious file upload.
- Manipulasi harga/diskon/ongkir.
- Replay dan duplicate request.
- Race condition dan overselling.
- Penyalahgunaan voucher.
- Kebocoran data.
- Denial of service dan resource exhaustion.
- Pencurian backup/secrets.
- Vulnerability dependency/supply chain.

Untuk fitur sensitif, identifikasi aktor, aset, trust boundary, ancaman, kontrol, dan test case.

## 5. Authentication

- Password disimpan menggunakan password hashing kuat seperti Argon2id atau bcrypt dengan parameter yang sesuai.
- Jangan menyimpan plaintext atau reversible password.
- API menggunakan JWT Bearer Token dengan header `Authorization: Bearer <token>` dan HS256.
- Logout mencabut token melalui tabel revocation; kegagalan baca revocation harus fail-closed.
- Token memiliki expiry dan klaim `jti` untuk pencabutan.
- Implementasi frontend saat ini menyimpan JWT di `localStorage` (`umkm_token`). JavaScript yang berjalan pada origin frontend, termasuk akibat XSS, dapat membaca dan mencuri token; token dapat digunakan sampai expiry atau revocation.
- React meng-escape teks interpolasi secara default, tetapi ini bukan mitigasi XSS menyeluruh. Repository tidak menunjukkan CSP atau sanitizer khusus; jangan menganggap kontrol tersebut sudah tersedia.
- `localStorage` bukan penyimpanan yang terlindung dari XSS. Hindari pola tersebut untuk token berumur panjang; catat kondisi saat ini sebagai risiko sampai ada perubahan yang disetujui dan diuji.
- Reset token acak, disimpan sebagai digest, expiry, sekali pakai.
- Forgot password tidak mengungkap apakah akun terdaftar.
- Registrasi publik hanya membuat customer.
- Admin MFA diwajibkan sebelum produksi.

## 6. Authorization

Setiap request privat memeriksa:
1. Sesi valid.
2. Role memiliki izin.
3. Aktor memiliki resource atau izin eksplisit.
4. Operasi valid untuk status resource saat ini.

Jangan mengandalkan route guard, hidden button, UUID, atau user ID dari browser sebagai pengganti authorization. Gunakan policy/authorization layer yang konsisten.

## 7. API and browser security

- HTTPS pada produksi.
- CORS allowlist per environment; production hanya HTTPS dari `CORS_ALLOWED_ORIGINS` dan menolak wildcard. Credentials CORS tidak diaktifkan karena autentikasi memakai Bearer Token.
- Rate limit.
- Validasi content type dan ukuran request.
- Pagination/filter dibatasi.
- Security headers: CSP, HSTS, X-Content-Type-Options, Referrer-Policy sesuai deployment.
- Error tidak membocorkan stack trace, SQL, path, atau secret.
- CORS diuji untuk origin lokal development dan allowlist production.
- Trusted proxy: jangan mempercayai `X-Forwarded-For` secara default (keputusan owner D3). Trusted proxy hanya dikonfigurasi setelah alamat proxy production diketahui dan diverifikasi. Rate limiting menggunakan `REMOTE_ADDR` via Rack.

## 8. Input/output/database

- Validasi semua input di backend.
- Gunakan ORM/parameterized query.
- Hindari interpolasi input ke SQL.
- Escape output sesuai konteks.
- Hindari rendering HTML tidak tepercaya.
- Allowlist field sort/filter.
- Batasi panjang, jumlah item, ukuran request, dan pagination.
- Terapkan foreign key, unique/check constraint, dan transaksi.
- Frontend validation hanya untuk UX.

### M9 reports and CSV controls

- `GET /admin/reports/dashboard`, `GET /admin/reports/sales`, `GET /admin/reports/orders`, `GET /admin/reports/products`, dan `GET /admin/reports/inventory` tersedia dan wajib admin-only melalui authorization backend. Basic CSV Export `GET /admin/reports/:report.csv` juga admin-only dan hanya mengizinkan `sales`, `orders`, serta `products`; Dashboard, Inventory, dan Payments tidak termasuk allowlist. Payments Report terpisah berstatus Deferred, bukan deliverable M9, dan belum dijadwalkan untuk milestone berikutnya. Analitik pembayaran/refund yang diperlukan MVP tersedia melalui Dashboard dan Sales Report; workflow operasional pembayaran dan refund tetap tersedia melalui endpoint operasional masing-masing. Advanced export improvements tetap Planned.
- Business timezone Rails untuk laporan adalah `Asia/Makassar` (WITA, UTC+08:00). ActiveRecord menyimpan timestamp menggunakan UTC. Filter memakai tanggal kalender WITA; tanggal awal dan akhir inklusif, interval query `[awal hari from, awal hari setelah to)`, dan rentang khusus maksimal 366 hari kalender. Batas WITA dikonversi ke timestamp UTC sebelum query.
- Sales Report `GET /admin/reports/sales` tersedia sebagai endpoint JSON admin-only M9-04. `from`/`to` wajib divalidasi sebagai tanggal ketat; `group_by` hanya menerima `day` atau `month`, default `day`, dan nilai lain ditolak HTTP 422. `totals` serta `series` hanya memuat agregat yang disetujui, tanpa PII, bukti pembayaran, atau referensi transfer.
- Sales Report mengelompokkan metrik memakai kalender WITA dan timestamp sumber masing-masing: order `created_at`, payment/produk `verified_at`, refund `processed_at`. Payment `paid`/`refunded` masuk, `rejected` tidak; hanya refund `processed` yang dikurangkan. Bucket harus berurutan, tidak keluar rentang, dan tetap ada dengan nilai nol jika kosong.
- CSV bukan bagian dari M9-04. Basic CSV Export tersedia untuk Sales, Orders, dan Products dengan batas 10.000 baris per file yang diperiksa sebelum lampiran dikirim. Jangan menambahkan kolom pelanggan atau informasi pembayaran sensitif ke response maupun ekspor.
- Penerimaan bersih dihitung sebagai payment yang pernah terverifikasi dan saat ini berstatus `paid` atau `refunded` berdasarkan `verified_at`, dikurangi refund `processed` berdasarkan `processed_at`. Status payment `rejected`, refund `pending`, dan refund `rejected` tidak dihitung sebagai penerimaan/deduksi. Payment mencakup ongkir; refund tidak dialokasikan ke produk atau ongkir. Agregasi payment/refund dipisah dari order items untuk mencegah double counting.
- Laporan produk menghitung bruto item pada order dengan payment terverifikasi dan menyajikan refund terpisah. Laporan order memakai `created_at` serta status terkini. Inventory Report admin-only memisahkan snapshot stok fisik, reserved, tersedia, dan movement fisik `stock_in`/`stock_out` berdasarkan `created_at`; reservation/release bukan penjualan atau stock-in/out. Produk aktif/nonaktif masuk bila memiliki stok/reservasi saat ini atau movement fisik dalam periode. Snapshot bukan histori stok lampau.
- Nama laporan untuk ekspor harus melalui allowlist. Ekspor hanya berisi kolom agregat yang dibutuhkan dan tidak menyertakan nama, email, telepon, alamat pelanggan, bukti pembayaran, atau referensi transfer.
- CSV memakai quoting standar serta BOM UTF-8. Quoting saja tidak mencegah formula injection: nilai teks yang diawali `=`, `+`, `-`, `@`, tab, atau karakter baris baru harus dinetralkan sebelum serialisasi.
- Timestamp ekspor menggunakan ISO 8601 dengan zona waktu jelas; nilai rupiah berupa integer.

### M10 analytics and report UI controls — backend CLOSED — PASS WITH NOTES; UI Implemented

- Advanced Analytics membandingkan periode pilihan dengan periode kalender tepat sebelumnya berdurasi hari yang sama, memakai `ReportingPeriod` (WITA, maksimal 366 hari, dan batas query UTC half-open). Definisi metrik M9 dipertahankan; nilai pembanding nol atau negatif menghasilkan delta persentase tidak tersedia, bukan pembagian yang menyesatkan.
- Dashboard/report UI dan integrasi CSV hanya untuk admin. Backend authorization tetap menjadi kontrol wajib; route guard frontend bukan otorisasi. Data analitik/ekspor tetap agregat minimum dan tidak boleh memuat PII pelanggan, bukti pembayaran, token, atau referensi transfer.
- CSV tetap hanya untuk Sales, Orders, Products dan mempertahankan batas 10.000 baris serta formula neutralization. Fitur M10 ini tidak menambah format, export async/background, Payments/Inventory export, atau retry database.
- Validasi periode dan filter wajib dilakukan server-side. Query plan dan pengukuran pada volume representatif diperlukan sebelum menambah index/schema atau membuat klaim kinerja. Tidak ada perubahan schema/index yang disetujui oleh kontrak ini.
- Endpoint backend perbandingan totals Advanced Analytics berstatus **CLOSED — PASS WITH NOTES**. Integrasi UI dashboard/laporan dan CSV telah **Implemented (M10)**; kontrol authorization, privasi, serta keterbatasan konsistensi snapshot SQLite di atas tetap berlaku.

## 9. M8 controls

- Customer cancellation uses ownership checks; admin cancellation and shipment actions require admin authorization.
- Payment approval and cancellation lock the order and payment in the same order to prevent both actions succeeding concurrently.
- Pending cancellation blocks proof resubmission and payment approval in the backend.
- Shipment transitions are validated server-side and do not accept arbitrary frontend status values.
- Reservation release, order cancellation, product counters, inventory movement, and audit log are atomic.
- Manual refund operations require admin authorization; customers cannot create or read refund details through the MVP API.
- Refund creation and processing serialize the payment-level limit check with writes; the sum of `pending` and `processed` refunds must not exceed the received payment amount. Rejected refunds do not count.
- Processing requires admin confirmation of the manual transfer and a `reference_number`. Transfer failure leaves the refund pending until resolved or rejected with a note; it is not reported as processed.
- Refund status, payment status and AuditLog updates are atomic. A payment remains `paid` after a partial refund and becomes `refunded` only when processed refunds total the payment amount. Refunds do not change order status or stock.
- Auto-completion only processes shipped orders at least seven days old and is safe to repeat.

## 10. File upload

Untuk bukti transfer:
- Private storage.
- Validasi extension, MIME, signature, dan ukuran.
- Jangan percaya Content-Type dari browser.
- Nama file internal acak.
- Cegah path traversal.
- File tidak boleh dieksekusi.
- Download melalui endpoint dengan authorization.
- Tetapkan retensi dan penghapusan.
- Pertimbangkan malware scanning sesuai risiko dan ketersediaan.

## 10. Payment and inventory integrity

- Backend menghitung harga.
- Bukti upload bukan bukti dana diterima.
- Admin berwenang yang mengesahkan pembayaran.
- Checkout menggunakan idempotency.
- Reservasi stok atomik.
- Concurrency test wajib.
- Payment approval idempotent.
- Reservation tidak double convert/release.
- Admin CRUD dan customer preview voucher tersedia pada M10-03A. Preview menghitung dari cart customer, tetapi tidak menahan kuota; checkout tetap melakukan validasi otoritatif.
- Integrasi checkout voucher **Implemented (M10-03B)**: request hanya menerima kode voucher opsional, yang dinormalisasi trim + uppercase sebelum validasi dan fingerprint. Kuota global/per-user (`reserved` + `used`, kecuali `released`), order, payment, inventory reservation/movement, voucher redemption `reserved`, cart clearing, dan response idempotency tersimpan dalam transaksi checkout. Rails SQLite adapter menggunakan transaksi `IMMEDIATE` secara default sehingga writer diserialisasi; SQLite tetap hanya memiliki satu writer aktif, dan WAL bukan multi-writer.
- Approval mengubah redemption `reserved` menjadi `used` dalam transaksi yang sama; expiry, cancellation yang disetujui, dan rejection setelah tenggat melepaskan redemption `reserved` melalui alur release. Penolakan cancellation tidak melepasnya; refund setelah redemption `used` tidak mengembalikan kuota pada MVP. Perubahan admin voucher dicatat di AuditLog; voucher tidak dihapus fisik.
- Payment proof deadline lifecycle backend berstatus **Implemented (M10-02A)**. Batas 12 jam berlaku untuk upload customer, bukan pemeriksaan admin. Bukti tepat waktu yang masih menunggu pemeriksaan tidak otomatis kedaluwarsa dan dapat disetujui setelah tenggat bila state masih memenuhi syarat. Rejection setelah tenggat mengubah payment menjadi `expired`, order menjadi `cancelled`, dan melepas reservasi stok serta voucher redemption `reserved` bila ada.
- Approval, rejection, expiry, dan cancellation memeriksa state terkini dalam transaksi yang diserialisasi oleh adapter SQLite; `.lock` tidak dianggap sebagai row-level lock. Rejection setelah tenggat mencatat perubahan proof/payment/order, release, `PaymentVerificationEvent`, dan `AuditLog` dalam satu transaksi. Kegagalan pencatatan event atau audit membatalkan transaksi. Payment `paid` tidak kembali menjadi `rejected` atau `expired`.
- Risiko Medium/follow-up: file bukti ditulis ke filesystem sebelum record database; rollback dapat meninggalkan file privat yatim. SQLite lock yang melewati busy timeout 5 detik dapat menggagalkan request/job dan belum ada retry generik. Pengujian belum mencakup seluruh kemungkinan lock failure atau memastikan jumlah AuditLog pada setiap interleaving.
- Endpoint Admin Voucher CRUD dan customer preview berstatus **Implemented (M10-03A)**. Preview hanya menerima `code` dari body JSON, menormalisasi trim + uppercase, dan memakai cart customer terautentikasi saat ini. Sebelum menghitung diskon, preview menolak seluruh cart jika ada produk/kategori nonaktif, quantity tidak valid, atau stok tersedia (`stock_on_hand - reserved_stock`) tidak mencukupi, memakai error 422 checkout `PRODUCT_UNAVAILABLE`, `INVALID_QUANTITY`, atau `STOCK_UNAVAILABLE`; diskon parsial tidak diberikan. Preview bersifat read-only dan tidak mengubah cart, stok/reserved stock, order, payment, redemption, inventory movement, atau idempotency state serta tidak mereservasi kuota. Sukses HTTP 200 menyediakan `valid`, `discount_amount`, dan `message` pada envelope response, dengan objek `voucher` yang hanya berisi `code`, `discount_type`, dan `discount_value`. Kode kosong/hilang menghasilkan HTTP 400 `INVALID_REQUEST`; cart kosong menghasilkan HTTP 422 `CART_EMPTY`; voucher yang tidak memenuhi aturan menghasilkan HTTP 422 dengan `valid: false` dan `error.code`/`error.message` dari allowlist `VOUCHER_*`. Respons tidak memuat ID internal, redemption, atau kuota pengguna lain. Admin CRUD dibatasi admin-only; respons normal hanya mengandung allowlist field voucher dan tidak memuat PII atau daftar redemption.
- Validasi otoritatif voucher saat checkout, normalisasi `voucher_code` sebelum fingerprint idempotency, penolakan kuota habis, dan rollback seluruh efek checkout tersedia pada M10-03B. Tanpa voucher, fingerprint checkout mempertahankan bentuk sebelumnya; kode voucher berbeda menyebabkan conflict untuk Idempotency-Key yang sama.
- SQLite concurrency untuk lifecycle payment memakai strategi serialisasi yang didukung adapter Rails proyek; pengujian mencakup interleaving approval-vs-expiry, approval-vs-rejection, rejection-vs-expiry, serta cancellation-vs-approval. Checkout voucher divalidasi di transaksi tulis checkout; SQLite tetap satu-writer dan busy/locked dapat menggagalkan request tanpa retry generik. Jangan mengandalkan row-level lock PostgreSQL atau menganggap `.lock` cukup. Payment lifecycle berstatus Implemented (M10-02A), dan checkout voucher berstatus Implemented (M10-03B).
- Refund `pending` + `processed` dibatasi dana payment yang diterima; refund `rejected` tidak mengurangi batas. Pemeriksaan agregat dilakukan di dalam transaksi yang terserialisasi agar request bersamaan tidak melewati batas.
- Perubahan stok/payment dicatat.
- Perubahan stok fisik hanya melalui endpoint admin dan allowlist produk; `reserved_stock` tidak dapat dikirim sebagai atribut. Perubahan stok membutuhkan `expected_stock_on_hand` untuk mencegah stale write, dan mismatch ditolak HTTP 409 tanpa perubahan data. Perubahan yang benar-benar terjadi memerlukan alasan yang disimpan bersama movement secara atomik.
- `GET /admin/inventory-movements` dilindungi authorization admin di backend. Filter menggunakan query parameter terikat/ORM, tipe movement allowlist, product ID divalidasi, dan tanggal memakai `ReportingPeriod` WITA maksimal 366 hari. Response memakai field allowlist operasional dan tidak memuat email, alamat, atau data customer.
- Riwayat movement dipaginasi di database dan dimuat bersama produk/aktor untuk menghindari N+1. SQLite tetap single-writer; busy timeout tidak menjadi jaminan multi-writer dan tidak ditambahkan retry generik.
- Wishlist customer berstatus **Implemented (M10)**. GET/add/delete wajib customer terautentikasi; semua akses item di-scope melalui `current_user`, bukan ID owner dari payload. Response menggunakan allowlist item dan data katalog yang diperlukan. Unique index wishlist-per-user serta pasangan wishlist/product menjadi perlindungan konsistensi. Produk inactive tidak dapat ditambahkan; item lama tetap dapat dilihat sebagai unavailable dan dihapus. Wishlist tidak mereservasi stok atau menjamin ketersediaan.
- Reviews berstatus **Implemented (M10 Reviews)**. Create dan update customer di-scope ke order item/review milik current user; kelayakan diturunkan server-side dari order completed dan payment paid/verified. Unique `order_item_id` mencegah review ganda. Public listing hanya memuat review visible pada produk/kategori aktif dan tidak menampilkan PII; akun customer yang nonaktif tetap anonim. Admin moderation admin-only, menerima allowlist visibility/reason, dan menulis AuditLog atomik. Kuota pembuatan 5 per customer per jam memakai counter persisten; kegagalan penyimpanan ditolak (fail-closed). Komentar teks harus di-render sebagai teks escaped; jangan gunakan HTML mentah.
- Backend Notifications berstatus **Implemented (M10 Notifications backend)**; UI, kanal eksternal, job/scheduler, dan inbox admin tidak tersedia. Endpoint customer mensyaratkan role customer, membatasi list/read ke `current_user`, menyamakan 404 untuk ID asing/tidak ada, dan mengabaikan field tulis yang tidak diizinkan dari client.
- Ketujuh event hanya dibuat dari transisi bisnis sah di dalam transaksi yang sama. Unique `(user_id, event_key)` mencegah duplikasi; kegagalan insert membatalkan transisi terkait. Ini berarti kegagalan penyimpanan notification dapat menggagalkan checkout/payment/cancellation/shipping/completion; SQLite tetap single-writer dan tidak ada retry database umum.
- Pesan adalah teks biasa yang di-escape saat dirender. Payload hanya membawa `order_id` navigasi internal yang divalidasi kepemilikannya saat response; tidak memuat password, JWT/token, data rekening, bukti pembayaran, atau PII yang tidak diperlukan. Notification bukan AuditLog. Tidak ada penghapusan otomatis/API delete pada MVP; retensi jangka panjang dan dampak FK `RESTRICT` pada penghapusan akun tetap perlu kebijakan operasional.

## 11. SQLite boundaries

- SQLite untuk satu backend instance pada tahap awal.
- WAL tidak membuat SQLite multi-writer.
- Gunakan local disk.
- Aktifkan foreign key dan busy timeout.
- Transaksi singkat.
- Batasi akses file database.
- Database tidak diekspos ke internet.
- Jangan menghapus WAL secara manual.
- Backup melalui mekanisme aman.
- Backup terenkripsi dan akses terbatas.
- Uji restore.
- Evaluasi PostgreSQL saat concurrency atau multi-instance menuntut.

## 12. Secrets and infrastructure

- JWT production secret harus tersedia melalui `JWT_SECRET` atau Rails credentials `jwt.secret`, minimal 32 byte (keputusan owner D10). Aplikasi gagal saat startup bila secret hilang/lemah tanpa membocorkan nilainya. Development/test memakai secret lokal terpisah. Verifikasi konfigurasi sebelum deployment. Aplikasi tidak boleh dijalankan dengan secret production yang hilang atau lemah.
- CORS production wajib menggunakan daftar origin HTTPS eksplisit; konfigurasi kosong, origin tidak valid, HTTP, atau wildcard ditolak.
- Secret melalui environment/secret manager.
- `.env`, credential, private key, database produksi, backup tidak masuk Git.
- `.env.example` boleh dilacak dan hanya memuat placeholder aman.
- Batasi SSH dan akun server.
- Firewall hanya membuka port yang diperlukan.
- Database tidak publik.
- Patch OS dan dependency.
- Pisahkan development, test, production.
- Least privilege untuk proses aplikasi dan backup.

## 13. Logging and incident response

Audit aktivitas:
- Login admin.
- Perubahan akun/role.
- Perubahan harga/stok.
- Payment approval/rejection.
- Cancellation.
- Refund creation, processing, and rejection, including actor, amount, status, and transfer reference where recorded.
- Perubahan setting penting.

Jangan log password, token, secret, atau bukti transfer mentah. Audit log aplikasi bersifat append-only secara konvensi, bukan immutable secara kriptografis. Salin log kritis ke penyimpanan terpisah.

### Production logging (keputusan owner D4)

- `RAILS_LOG_LEVEL=info` atau level yang lebih tinggi untuk production normal.
- Hindari `debug` di production karena dapat mengekspos SQL bind values.
- Konfigurasi aktual harus diverifikasi sebelum deployment.
- `filter_parameters` tidak dianggap sebagai perlindungan SQL bind values — parameter filtering hanya berlaku untuk request parameters, bukan Active Record SQL bind payloads.

### AuditLog protection (keputusan owner D5)

- Model-level protection diterima untuk MVP (`readonly?` pada model `AuditLog` mencegah `update`, `update!`, `destroy`, `destroy!`, `delete` pada record yang sudah tersimpan).
- Bulk operations (`delete_all`, `update_all`, `update_columns`) dan raw SQL dapat melewati perlindungan model-level. Ini bukan database-level immutability.
- Keterbatasan ini dicatat sebagai residual risk. Database trigger ditunda untuk evaluasi hardening berikutnya (M12).

Prosedur insiden:
1. Identifikasi dan klasifikasi.
2. Batasi dampak.
3. Amankan bukti/log.
4. Cabut sesi/credential terkompromi.
5. Pulihkan dari sumber tervalidasi.
6. Periksa integritas data.
7. Dokumentasikan akar masalah dan mitigasi.

## 14. Privacy and retention

- Kumpulkan data minimum.
- Batasi akses berdasarkan kebutuhan.
- Tetapkan retensi data.
- Lindungi backup dan ekspor.
- Jangan mengirim data pribadi ke log/analytics yang tidak diperlukan.
- Penghapusan/anonimisasi mempertimbangkan histori transaksi dan kewajiban hukum.
- Kebijakan final ditinjau terhadap ketentuan perlindungan data yang berlaku.

### Kebijakan retensi data (keputusan owner D2, D7)

| Kategori | Periode retensi | Keterangan |
|----------|-----------------|------------|
| IP address / user-agent (`audit_logs`) | 90 hari | Dihapus atau dianonimkan setelah periode. Mekanisme cleanup menjaga catatan audit lainnya. |
| Bukti pembayaran (`payment_proofs`) | 1 tahun setelah transaksi selesai | File bukti dihapus atau dianonimkan setelah periode. |
| Audit log transaksi | 2 tahun | Catatan audit sistem pertahankan untuk keperluan investigasi. |
| Data pelanggan | Selama akun aktif | Setelah penghapusan akun, evaluasi kewajiban retensi transaksi dan hukum. |

Periode ini adalah kebijakan awal proyek yang harus ditinjau terhadap regulasi dan kebutuhan bisnis sebelum production — tidak diklaim sebagai kepastian kepatuhan hukum.

## 15. Security test checklist

- Customer A tidak dapat mengakses order Customer B.
- Customer tidak dapat mengakses admin API.
- Manipulasi role ditolak.
- SQL injection tidak berhasil.
- XSS tidak dieksekusi.
- Request privat tanpa JWT Bearer Token valid ditolak.
- Origin CORS tidak dikenal ditolak.
- Login rate limit berfungsi.
- File invalid/berbahaya ditolak.
- Proof tidak dapat diakses publik.
- Checkout concurrent tidak oversell.
- Idempotency mencegah order duplikat.
- Approval tidak double-process.
- Refund tidak melebihi dana.
- Secret tidak ditemukan di repository/log.
- Backup dapat dipulihkan.

## 16. Security acceptance

Fitur sensitif memerlukan authentication, authorization, ownership, validation, negative, concurrency (bila relevan), audit, dan regression tests.

## 17. Referensi

Gunakan versi resmi terkini OWASP Top 10, OWASP API Security Top 10, OWASP ASVS, dokumentasi keamanan Rails, dokumentasi SQLite, serta ketentuan perlindungan data pribadi yang berlaku. Referensi bukan bukti sertifikasi atau kepatuhan otomatis.

## 18. PaymentProof Cleanup — Residual Security Considerations

### TOCTOU (Time-of-Check-Time-of-Use)

`PaymentProofCleanupService` melakukan penghapusan file fisik setelah validasi melalui `VerifiedStorageFile.open`. Pola ini memiliki **residual TOCTOU risk** yang tidak dapat dihilangkan sepenuhnya secara portabel:

- Validasi descriptor-based (`VerifiedStorageFile.open` dengan `NOFOLLOW` + `File.identical?`) memastikan file yang dibuka adalah file yang divalidasi.
- `File.unlink(path)` menggunakan path, bukan file descriptor. Window antara validasi dan unlink (biasanya < 1ms) dapat dieksploitasi untuk swap file.
- **Linux**: `NOFOLLOW` tersedia, melindungi `open`; `unlink` tetap path-based.
- **Windows**: `File::NOFOLLOW` tidak tersedia; validasi descriptor tidak memproteksi dari symlink swap.

**Mitigasi yang diterapkan:**
1. Re-validasi tepat sebelum `File.unlink` (minimasi window).
2. Direktori `storage/private/payment_proofs` **wajib** dikunci aksesnya:
   - Linux: mode `0750`, owned by app user.
   - Windows: ACL write hanya untuk app service account + Administrators.
3. `VerifiedStorageFile` menolak symlink component manapun di path relatif root.
4. Logging kegagalan untuk audit trail.

**Asumsi filesystem (wajib dipenuhi deployment):**
- Single-host, local persistent storage (keputusan D9).
- Direktori storage tidak di-mount/bind ulang saat runtime.
- Tidak ada proses lain yang menulis ke direktori storage selain aplikasi.

### Duplicate Reference Protection

Sebelum penghapusan, service memeriksa `PaymentProof.where(storage_key: ...).where.not(id: ...).exists?`. Jika ada referensi lain:
- File **tidak dihapus** (kategori `skipped`).
- Kedua record `PaymentProof` utuh.
- Tidak ada unique index database (collision probability 2^-256 negligible).

### Dry-Run Default

`dry_run: true` adalah default. Eksekusi nyata (`dry_run: false`) **hanya** dijalankan setelah:
1. Dry-run diverifikasi statistiknya.
2. Backup database DAN direktori `storage/private/payment_proofs` tersedia.

### Tidak Ada AuditLog Event

Job ini maintenance sistem, bukan aksi user/admin. Tidak membuat `AuditLog` entry untuk menghindari pollution audit trail 2-tahun. Logging via Rails logger (structured, no PII).

# M7 controls

- Upload memeriksa ukuran, ekstensi yang diizinkan, dan MIME berdasarkan isi file menggunakan Marcel.
- Storage key memakai random token, bukan nama file asli; file disimpan di `storage/private/payment_proofs`.
- Customer dan admin melakukan ownership/role authorization di backend.
- Approval mengunci payment, order, reservation, dan product dalam satu transaksi; state check mencegah double approval.
- Approval mencatat `PaymentVerificationEvent`, `AuditLog`, konversi reservation, pengurangan stok, dan inventory movement secara atomik.
