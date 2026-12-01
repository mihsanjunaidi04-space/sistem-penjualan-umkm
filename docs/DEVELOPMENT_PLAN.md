# DEVELOPMENT PLAN
## Sistem Informasi Penjualan UMKM

**Versi:** 1.0  
**Metode:** Milestone bertahap dengan quality gate

## 1. Prinsip pelaksanaan

- Audit repository sebelum coding.
- Ikuti dokumen yang disetujui.
- Kerjakan satu milestone pada satu waktu.
- Jangan membangun seluruh aplikasi sekaligus.
- Setiap milestone memiliki test dan acceptance criteria.
- Perubahan bisnis/schema/API harus memperbarui dokumentasi.
- Jangan mengklaim test berhasil tanpa menjalankannya.

## 2. Milestone

### M0 — Repository audit
- Periksa status Git, struktur, runtime, dependency, konfigurasi, kode, migration, dan test.
- Identifikasi implementasi yang sudah ada.
- Buat gap report terhadap dokumen.
- Jangan menghapus atau membangun ulang tanpa alasan.

**Gate:** audit dan rencana kerja disetujui.

### M1 — Backend foundation
- Rails API-only configuration.
- Environment development/test.
- Error handling dan logging dasar.
- CORS sesuai origin development.
- Health check.
- Test framework.

**Gate:** aplikasi berjalan, konfigurasi aman, test dasar berhasil.

### M2 — Database and domain model
- Implementasikan migration bertahap.
- Foreign key, unique/check constraints, indexes.
- Model dan associations.
- Seed data development yang aman.
- Test relasi dan constraint.

**Gate:** migration up/down teruji; constraint aktif; tidak ada data sensitif di seed.

### M3 — Frontend foundation
- React/Vite/TypeScript.
- Router dan layout dasar.
- Design tokens.
- API client.
- Error/loading/empty states.
- Struktur feature-based secukupnya.

**Gate:** build dan lint berhasil; layout responsive dasar.

### M4 — Authentication and authorization
- Register/login/logout/me.
- JWT Bearer Token dan secret management.
- Password reset.
- Role admin/customer.
- Ownership policy.

**Gate:** JWT validation/revocation, rate limit, role, ownership, dan negative tests.

### M5 — Product and catalog
- Category/product CRUD.
- Public catalog/detail.
- Product images.
- Pagination, filtering.
- Admin authorization.

**Gate:** validasi, upload security, public/admin access tests.

### M6 — Cart and checkout
- Cart.
- Address selection.
- Shipping method selection.
- Server-side price calculation.
- Idempotency.
- Stock reservation.
- Order snapshots.

**Gate:** rollback, duplicate request, concurrent checkout, overselling tests.

Reservasi kedaluwarsa diproses oleh `InventoryReservationExpiryJob`. Pada lingkungan tanpa scheduler, jalankan `bin/rails runner "InventoryReservationExpiryJob.perform_now"` secara berkala melalui scheduler deployment yang dipilih. Solid Queue ditunda untuk MVP (keputusan owner D1). Kedua job (`InventoryReservationExpiryJob` dan `OrderCompletionJob`) tersedia dan dapat dijalankan manual. Aktivasi scheduler dievaluasi kembali pada tahap pre-production.

### M7 — Payment
- Payment instructions.
- Private proof upload.
- Admin verification/rejection.
- Resubmission policy.
- Payment deadline handling.

**Gate:** private file access, payment state machine, double approval prevention, stock conversion.
### M8 — Orders, cancellation, shipping, and manual refunds

- Customer order history/detail.
- Cancellation request.
- Admin approval/rejection.
- Shipment creation and status.
- Auto-completion job.
- Admin manual refund workflow: partial/full refund records, pending/processed/rejected transitions, transfer reference, and AuditLog.
- Payment-level refund cap checked transactionally: `pending` + `processed` must not exceed the received payment amount; rejected records do not count.
- Payment remains `paid` after partial refund and becomes `refunded` only when processed refund total equals the payment amount. Refund does not change order status or stock.

**Gate:** order/payment/refund transition tests, concurrent refund-limit tests, audit rollback tests, stock consistency, job idempotency.

### M9 — Dashboard and basic reports (MVP completion)

M9 is part of completing the MVP and follows the core order, payment, cancellation, shipping, and manual refund flows in M8. It depends on the persisted payment and refund records and their audited status transitions. It covers only the dashboard summary and basic operational reports required by the PRD:
- Dashboard summary.
- Basic sales/order/product/inventory reports.
- M9-04 implements the admin-only JSON Sales Report at `GET /admin/reports/sales`, with required `from`/`to`, `group_by=day|month` (default `day`), independent period totals, and zero-filled chronological WITA buckets.
- M9-04 acceptance tests cover each metric's source timestamp/status, payment/refund separation, empty buckets, period and grouping validation, authorization, and reconciliation with overlapping dashboard totals.
- Timezone laporan `Asia/Makassar` (WITA, UTC+08:00) sudah diterapkan sebagai business timezone Rails. ActiveRecord tetap menyimpan timestamp dalam UTC; filter mengubah batas kalender WITA ke timestamp UTC dan respons/ekspor menyebut timezone.
- Periode cepat: hari ini, 7 hari kalender terakhir termasuk hari ini, dan 30 hari kalender terakhir termasuk hari ini. Rentang khusus memakai tanggal awal/akhir inklusif maksimal 366 hari kalender; query memakai `[awal hari from, awal hari setelah to)` WITA.
- Jumlah order berdasarkan `orders.created_at`, dengan status terkini. Histori status order pada tanggal lampau tidak termasuk M9.
- Pembayaran terverifikasi adalah payment yang pernah berhasil diverifikasi dan berstatus `paid` atau `refunded`, berdasarkan `payments.verified_at`; status wajib diperiksa karena rejection juga dapat mengisi timestamp tersebut.
- Refund dikurangi dari penerimaan hanya jika berstatus `processed`, berdasarkan `refunds.processed_at`; refund parsial memakai nominal aktual, sedangkan `pending` dan `rejected` dikecualikan. Refund pada suatu periode dapat melebihi penerimaan periode tersebut sehingga hasil periodik negatif tanpa menjadi kesalahan perhitungan.
- **Penerimaan Bersih** = total payment terverifikasi dikurangi total refund `processed`. Payment mencakup subtotal, diskon, dan ongkir; refund tidak dialokasikan ke produk atau ongkir. Metrik ini bukan pendapatan produk.
- Laporan produk memakai kuantitas dan subtotal item dari order dengan payment terverifikasi (`paid` atau `refunded`); nilai bruto produk dan refund disajikan terpisah. Agregasi payment/refund dipisahkan dari order items untuk menghindari double counting.
- Snapshot inventory memisahkan `stock_on_hand`, `reserved_stock`, dan stok tersedia (`stock_on_hand - reserved_stock`). Laporan pergerakan fisik hanya menghitung `stock_in`/`stock_out`; `reservation`/`reservation_release` tidak dianggap penjualan atau perubahan stok fisik. Snapshot menunjukkan kondisi saat diminta, bukan histori stok.
- M9-08 menyediakan endpoint JSON admin-only `GET /admin/reports/inventory`, dengan periode wajib dari `ReportingPeriod`, pagination, snapshot stok saat ini, dan agregasi pergerakan fisik `stock_in`/`stock_out` berdasarkan `created_at`. Laporan mencakup produk aktif/nonaktif dengan stok/reservasi saat ini atau pergerakan pada periode; reservation dan tipe movement lain dikecualikan.
- M9-04 mencakup Sales Report JSON. M9-07 Basic CSV Export kini tersedia admin-only untuk Sales, Orders, dan Products melalui allowlist, dibatasi 10.000 baris sebelum file dibuat, meminimalkan data, dan menetralkan formula injection. Dashboard, Inventory, dan Payments tidak termasuk ekspor basic ini; advanced report export improvements tetap Planned di M10.
- Payments Report terpisah berstatus Deferred, bukan deliverable M9 dan belum dijadwalkan. Cakupannya telah direkonsiliasi berdasarkan PRD dan API_DOCUMENTATION; penutupan M9 tidak bergantung pada implementasi Payments Report terpisah.

**Gate:** report values reconcile with source transactions.

### M10 — Advanced features
Implementasikan bertahap:
- Advanced inventory **Implemented (M10 Advanced Inventory)**: alasan wajib untuk perubahan stok fisik admin, stale-write precondition, admin-only read-only inventory movement history dengan filter/pagination, dan halaman Riwayat Stok tersedia. Reservation/checkout lifecycle yang sudah ada dipertahankan. Form stok, pemuatan/filter/pagination riwayat, error state, dan penanganan request usang memiliki test perilaku frontend.
- Voucher M10-03A (Admin CRUD dan customer preview) serta M10-03B (integrasi checkout) telah **Implemented**. Checkout melakukan validasi otoritatif, perhitungan diskon dan kuota dalam transaksi, menyimpan snapshot order, dan mengelola redemption `reserved` → `used`/`released` pada lifecycle pembayaran.
- Wishlist **Implemented (M10)**: customer dapat membaca, menambahkan, dan menghapus item pada wishlist tunggal miliknya; produk duplikat idempotent, item produk inactive tetap dapat dihapus, serta tidak ada reservasi stok.
- Reviews **Implemented (M10 Reviews)**: customer dapat melihat item pembelian eligible, membuat satu review per order item dan mengedit review visible miliknya; public product reviews memakai aggregate/pagination; admin dapat moderasi visibilitas dengan alasan dan AuditLog atomik. Pembuatan dibatasi 5 per customer per jam.
- Notifications backend **Implemented (M10 Notifications backend)**: tujuh event in-app customer-only, persisted event-key deduplication, transaksi atomic dengan business transitions, dan API list/read-one/read-all. UI customer, admin inbox, kanal eksternal, job, dan scheduler tetap belum tersedia.
- Advanced Analytics backend `GET /admin/reports/analytics` — **CLOSED — PASS WITH NOTES**: membandingkan totals report Sales, Orders, Products serta menyajikan series current/previous terpisah berdasarkan kalender WITA, `ReportingPeriod`, bucket dan definisi metrik M9. Delta absolut tidak dibulatkan; persentase dibatasi enam angka desimal dan null jika pembanding nol/negatif. Tidak ada delta bucket, per-produk, inventory snapshot, definisi finansial baru, atau rekonstruksi histori status. Snapshot konsisten lintas query belum dijamin karena transaksi SQLite default akan mengambil writer lock; keterbatasan dicatat di API_DOCUMENTATION.
- Integrasi UI admin dashboard/laporan — **Implemented (frontend M10)**: dashboard terhubung ke data M9 (`GET /admin/reports/dashboard`), halaman `AdminReportsPage` menampilkan analitik perbandingan (`GET /admin/reports/analytics`), periode current/previous, metrik Sales/Orders/Products, series terpisah, serta loading/empty/error/401/403/validasi periode WITA. Tidak ada UI analitik customer; authorization backend tetap wajib.
- Advanced Report Export — **Implemented (frontend M10)**: integrasi UI untuk CSV Sales, Orders, dan Products yang sudah tersedia melalui M9, mempertahankan service laporan, periode, allowlist, batas 10.000 baris, penanganan error Blob JSON, BOM UTF-8 dan perlindungan formula. XLSX/PDF, async/background, batas lebih tinggi, tanpa periode, serta Payments/Inventory export tidak termasuk tanpa keputusan terpisah. Payments Report tetap Deferred.

**Gate:** setiap fitur memiliki PRD/API/schema/UI/test yang konsisten.

Notifications backend gate terpenuhi pada M10 Notifications backend: auth/ownership, read-one/read-all, unread count, pagination, tujuh event, rollback, deduplikasi dan SQLite concurrency telah diimplementasikan serta diuji. UI customer masih memiliki gate tersendiri: loading/empty/error/retry, badge, read state, dan navigasi order ownership-protected.

Gate voucher: validasi fixed/percentage, minimum subtotal sebelum diskon (tanpa ongkir), pembulatan persentase ke bawah, kuota global/per-user dengan nilai nol berarti tanpa batas, kode trim+uppercase, satu voucher per order, serta periode mulai inklusif/kedaluwarsa eksklusif. Kuota menghitung `reserved` + `used` dan mengecualikan `released`; pemeriksaan kuota dan penyimpanan redemption harus aman terhadap checkout bersamaan pada SQLite single-writer. Approval mengubah redemption menjadi `used`; expiry atau pembatalan yang disetujui sebelum approval melepasnya; refund setelah `used` tidak memulihkan kuota.

Status payment proof deadline lifecycle backend: **Implemented (M10-02A)**. Batas 12 jam adalah tenggat upload customer, bukan SLA pemeriksaan admin. Bukti tepat waktu mempertahankan reservasi selama pemeriksaan dan boleh disetujui setelah tenggat jika state payment/order masih memenuhi syarat. Rejection sebelum tenggat hanya mengizinkan upload ulang sampai batas awal; rejection setelah tenggat mengubah proof menjadi `rejected`, payment menjadi `expired`, order menjadi `cancelled`, serta melepas reservasi stok dan redemption `reserved` bila ada. PaymentVerificationEvent dan AuditLog berada dalam transaksi rejection yang sama; kegagalan pencatatannya membatalkan transisi database. Bukti yang belum diperiksa tidak otomatis ditolak atau dilepas. Payment `paid` tidak kembali menjadi `rejected`/`expired`. Approval, rejection, expiry, dan cancellation memeriksa state terkini dan diserialisasi dengan transaksi yang didukung adapter SQLite, tanpa mengandalkan row-level lock.

Pengujian mencakup empat interleaving: approval-vs-expiry, approval-vs-rejection, rejection-vs-expiry, dan cancellation-vs-approval. Risiko yang masih terbuka: file bukti dapat menjadi file privat yatim jika transaksi database rollback setelah penulisan filesystem; SQLite lock yang melewati busy timeout 5 detik dapat menggagalkan request/job dan belum ada retry generik; test belum mencakup seluruh kemungkinan lock failure atau memeriksa jumlah AuditLog pada setiap interleaving. Risiko ini tidak mengubah status implementasi lifecycle, tetapi tetap perlu ditangani/dipantau.

### M11 — Integration and acceptance
- End-to-end customer flow.
- End-to-end admin flow.
- Failure and retry paths.
- Regression tests.
- Usability checks.

**Gate:** semua skenario penerimaan utama lulus atau blocker tercatat.

### M12 — Security and performance hardening
- Threat-model review.
- OWASP-oriented testing.
- Dependency scan.
- Access-control review.
- Concurrency/load test.
- Backup/restore drill.
- Monitoring/logging review.

**Gate:** tidak ada critical/high issue yang belum ditangani atau diterima secara eksplisit dengan mitigasi.

### M13 — Deployment and documentation
- Environment production.
- HTTPS.
- JWT secret management dan CORS allowlist.
- Secret management.
- Admin MFA.
- Backup schedule.
- Monitoring.
- Runbook dan dokumentasi.

**Gate:** deployment checklist, restore test, dan smoke test.

## 3. Urutan prioritas

Jangan mengerjakan dashboard dekoratif atau fitur lanjutan sebelum alur inti aman:
1. Authentication/authorization.
2. Catalog.
3. Cart/checkout.
4. Stock reservation.
5. Payment verification.
6. Order processing.
7. Shipping.
8. Cancellation/refund.
9. Reports.
10. Advanced features.

## 4. Quality gates lintas milestone

### Security
- AuthN/AuthZ.
- Ownership.
- JWT/CORS.
- Input validation.
- File security.
- Rate limit.
- Audit.
- Secret management.

### Data integrity
- FK/unique/check.
- Transactions.
- Idempotency.
- Concurrency.
- Rollback.
- State machine.

### Frontend
- Responsive.
- Accessible.
- Loading/empty/error/success.
- Tidak membocorkan data.
- Tidak mengandalkan route guard sebagai security.

### Documentation
- PRD, DATABASE, API, DESIGN, SECURITY, dan AGENTS konsisten.
- Update dokumen sebelum/bersamaan perubahan kontrak.

## 5. Pengujian performa

Angka berikut adalah target uji awal, bukan klaim kapasitas:
- 1.000 akun terdaftar.
- 100 concurrent users.
- 5.000 produk.
- 50.000 order.
- 200.000 order items.
- 10 request checkout bersamaan.

Target awal yang dapat diuji:
- API p95 < 1 detik untuk endpoint sederhana.
- Catalog/detail p95 < 2 detik.
- Dashboard p95 < 3 detik.
- Checkout p95 < 3 detik pada lingkungan uji yang ditetapkan.

Catat hardware, dataset, tool, konfigurasi, dan hasil aktual. Jangan menyatakan target tercapai tanpa benchmark.

## 6. SQLite and scaling

Tahap awal menggunakan satu Rails instance dengan SQLite pada local disk. Pantau busy errors, write contention, ukuran database, backup, dan response time. Evaluasi PostgreSQL sebelum kebutuhan multi-instance atau write concurrency melampaui desain awal. Redis, object storage, queue, dan load balancer ditambahkan hanya berdasarkan kebutuhan terukur.

### Deployment topology (keputusan owner D9)

- Target deployment adalah single-host.
- SQLite menggunakan persistent local storage.
- Tidak menggunakan shared SQLite database untuk multi-host.
- Reverse proxy diperbolehkan, tetapi konfigurasi trusted proxy harus spesifik dan diverifikasi (lihat D3 di SECURITY.md).

## 7. Definition of Done

Task selesai jika:
- Scope terpenuhi.
- Aturan bisnis benar.
- Authorization dan ownership diuji.
- Integritas database terjaga.
- Test relevan dijalankan dan hasil dicatat.
- Tidak ada regresi yang tidak dijelaskan.
- Dokumentasi diperbarui.
- Risiko dan pekerjaan tertunda dilaporkan.

## 8. Format laporan milestone

1. Tujuan.
2. File dibuat/diubah.
3. Aturan bisnis.
4. Schema/relasi.
5. Kontrol keamanan.
6. Test dan hasil aktual.
7. Risiko/limitasi.
8. Dokumentasi.
9. Langkah berikutnya.

## 9. Keputusan Owner (F05-06)

Keputusan berikut telah disetujui pemilik proyek dan merupakan referensi untuk implementasi dan dokumentasi:

| ID | Keputusan | Ringkasan | Lokasi dokumentasi |
|----|-----------|-----------|-------------------|
| D1 | Scheduler | Solid Queue ditunda untuk MVP. Job dijalankan manual via `bin/rails runner`. Aktivasi scheduler dievaluasi pada pre-production. | DEVELOPMENT_PLAN.md (M6, M8), SECURITY.md (M8 controls) |
| D2 | IP/User-Agent retention | 90 hari. Cleanup mechanism ditunda. | DATABASE.md (section 8), SECURITY.md (section 14) |
| D3 | Trusted proxy | Jangan percaya `X-Forwarded-For` secara default. Konfigurasi setelah proxy production diketahui. | SECURITY.md (section 7) |
| D4 | Production logging | `RAILS_LOG_LEVEL=info` atau lebih tinggi. Hindari `debug`. `filter_parameters` tidak melindungi SQL bind values. | SECURITY.md (section 13) |
| D5 | AuditLog protection | Model-level protection diterima untuk MVP. Bulk/raw SQL dapat bypass. Database trigger ditunda ke M12. | SECURITY.md (section 13), DATABASE.md (section 4.9) |
| D6 | auth_sessions | Ditandai deferred, bukan bagian dari MVP. `jwt_revocations` adalah mekanisme aktual. | DATABASE.md (section 3, 4.1) |
| D7 | Data retention policy | IP 90 hari; bukti pembayaran 1 tahun; audit log 2 tahun; data pelanggan selama akun aktif. Kebijakan awal, bukan kepastian hukum. | DATABASE.md (section 8), SECURITY.md (section 14), PRD.md (section 11) |
| D8 | Dispute | Fitur dispute tidak termasuk MVP. Auto-completion tanpa dispute exception handling. | PRD.md (section 6.5), DATABASE.md (section 6.6) |
| D9 | Deployment topology | Single-host. SQLite persistent local storage. Tidak ada shared SQLite multi-host. | DEVELOPMENT_PLAN.md (section 6), DATABASE.md (section 2) |
| D10 | JWT production secret | Minimal 32 byte via `JWT_SECRET` atau Rails credentials `jwt.secret`. Verifikasi sebelum deployment. | SECURITY.md (section 12), AGENTS.md (section 12) |
