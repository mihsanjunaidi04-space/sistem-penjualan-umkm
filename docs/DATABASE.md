# DATABASE DESIGN
## Sistem Informasi Penjualan UMKM

**Versi:** 1.1
**Database awal:** SQLite
**ORM:** Active Record (Rails)

## 1. Prinsip desain

- Integritas data ditegakkan melalui foreign key, unique index, check constraint, transaksi, dan validasi aplikasi.
- Nilai uang disimpan sebagai integer rupiah.
- Timestamp disimpan dalam UTC.
- Data transaksi menggunakan snapshot agar histori tidak berubah ketika data produk/alamat diedit.
- File bukti pembayaran disimpan di private storage; database hanya menyimpan metadata dan storage key.
- Perubahan stok dan transaksi harus dapat ditelusuri.
- Data transaksi penting tidak dihapus secara fisik melalui operasi normal.

## 2. Konfigurasi SQLite

- Foreign keys aktif.
- WAL digunakan setelah diuji pada environment.
- Busy timeout dikonfigurasi.
- Transaksi dibuat singkat.
- Database berada pada disk lokal.
- Satu backend instance untuk SQLite.
- WAL tidak menghilangkan batas satu writer aktif.
- Backup menggunakan mekanisme SQLite yang aman dan mencakup konsistensi WAL.
- Jangan menyalin atau menghapus file database/WAL secara sembarangan saat aplikasi aktif.

## 3. Daftar tabel

Rancangan ini terdiri dari **31 tabel**:

1. `users`
2. `addresses`
3. `auth_rate_limit_counters`
4. `password_reset_tokens`
5. `categories`
6. `products`
7. `product_images`
8. `carts`
9. `cart_items`
10. `orders`
11. `order_items`
12. `payments`
13. `payment_proofs`
14. `payment_verification_events`
15. `inventory_reservations`
16. `inventory_movements`
17. `shipping_methods`
18. `shipments`
19. `vouchers`
20. `voucher_redemptions`
21. `wishlists`
22. `wishlist_items`
23. `reviews`
24. `notifications`
25. `audit_logs`
26. `idempotency_keys`
27. `store_settings`
28. `cancellation_requests`
29. `refunds`
30. `jwt_revocations`
31. `refund_idempotency_keys`

**Catatan:** `auth_sessions` tercantum dalam rancangan awal (versi 1.0) namun **tidak diimplementasikan** — tidak ada migration, tidak ada tabel di schema, dan `database_integrity_spec.rb` memverifikasi ketiadaan tabel ini. Revocation JWT menggunakan tabel `jwt_revocations` (lihat tabel 30). Keputusan `auth_sessions` masih ditunda.

## 4. Struktur tabel konseptual

Kolom `id`, `created_at`, dan `updated_at` yang lazim pada Rails tidak selalu diulang pada setiap daftar.

### 4.1 Identity

**users**
- `name`, `email` (unique), `password_digest`, `role`, `phone`, `is_active`, `email_verified_at`.
- Role: `admin`, `customer`.
- Registrasi publik hanya membuat customer.

**addresses**
- `user_id` FK, `recipient_name`, `phone`, `address_line`, `province`, `city`, `district`, `postal_code`, `notes`, `is_default`.
- User memiliki banyak alamat; akses dibatasi pemilik.

**auth_rate_limit_counters**
- `key` (unique), `count`, `window_started_at`, `expires_at`.
- Digunakan oleh `AuthRateLimiter` untuk melacak percobaan login/registrasi per IP dan email (HMAC-SHA256).
- `count` tidak negatif (check constraint).
- Dibersihkan secara berkala oleh `AuthRateLimiter.cleanup_expired!`.

**password_reset_tokens**
- `user_id` FK, `token_digest`, `expires_at`, `used_at`.
- Token acak, sekali pakai, memiliki expiry.

**auth_sessions (ditunda)**
- Direncanakan pada rancangan awal namun **belum diimplementasikan**.
- Tidak ada migration, tidak ada tabel di schema.
- Revocation JWT saat ini menggunakan tabel `jwt_revocations` (tabel 30).
- Keputusan implementasi atau penghapusan dari rancangan ditunda.

### 4.2 Catalog

**categories**
- `name`, `slug` unique, `description`, `is_active`.

**products**
- `category_id` FK, `name`, `slug` unique, `sku` unique, `description`, `price`, `stock_on_hand`, `reserved_stock`, `is_active`.
- Harga dan stok tidak negatif.
- `reserved_stock <= stock_on_hand`.
- Stok tersedia = `stock_on_hand - reserved_stock`.

**product_images**
- `product_id` FK, `storage_key`, `alt_text`, `position`.
- Validasi file dan storage dilakukan di aplikasi.

### 4.3 Cart

**carts**
- `user_id` FK.
- Satu cart aktif per customer pada MVP.

**cart_items**
- `cart_id` FK, `product_id` FK, `quantity`.
- Unique `(cart_id, product_id)`.
- Quantity > 0.
- Harga cart bukan sumber kebenaran checkout.

### 4.4 Order dan payment

**orders**
- `order_number` unique, `user_id` FK, `shipping_method_id` FK.
- `status`, `subtotal`, `discount_amount`, `shipping_cost`, `total_amount`.
- `voucher_code_snapshot`, `recipient_name_snapshot`, `recipient_phone_snapshot`, `shipping_address_snapshot`, `customer_notes`.
- `payment_deadline_at`, `shipped_at`, `completed_at`, `cancelled_at`.
- Status: `awaiting_payment`, `processing`, `shipped`, `completed`, `cancelled`.

**order_items**
- `order_id` FK, `product_id` FK.
- `product_name_snapshot`, `sku_snapshot`, `unit_price`, `quantity`, `subtotal`.
- Snapshot mempertahankan histori produk dan harga.

**payments**
- `order_id` unique FK, `payment_method`, `amount`, `status`, `verified_by` FK users, `verified_at`, `rejection_reason`.
- Status: `pending`, `waiting_verification`, `paid`, `rejected`, `expired`, `refunded`.
- Satu payment per order untuk MVP.

**payment_proofs**
- `payment_id` FK, `storage_key`, `original_filename`, `mime_type`, `file_size`, `status`, `uploaded_at`, `reviewed_at`.
- Status proof: `submitted`, `approved`, `rejected`.
- Mendukung riwayat unggah ulang.

**payment_verification_events**
- `payment_id` FK, `payment_proof_id` FK (nullable), `admin_id` FK users, `decision` (`approved`/`rejected`), `reason`, `created_at`.
- Histori append-only keputusan verifikasi pembayaran (M7).
- `payments.verified_by`, `verified_at`, `rejection_reason` tetap snapshot keputusan terakhir.

**jwt_revocations**
- `jti` (unique), `expires_at`.
- Menyimpan JWT yang dicabut (logout) hingga expiry token asli.
- Unique index pada `jti` mencegah duplikasi revocation.
- Digunakan oleh `JwtService.revocation_status` (fail-closed: gagal baca = token dianggap revoked).

### 4.5 Inventory

**inventory_reservations**
- `order_id` FK, `product_id` FK, `quantity`, `status`, `expires_at`, `converted_at`, `released_at`.
- Unique `(order_id, product_id)`.
- Status: `reserved`, `converted`, `released`.

**inventory_movements**
- `product_id` FK, optional `order_id` FK, `movement_type`, `quantity`, `stock_before`, `stock_after`, `reference`, `notes`, `created_by` FK users.
- Movement: `stock_in`, `stock_out`, `reservation`, `reservation_release`, `reservation_conversion`, `adjustment`, `return`.
- Riwayat normal bersifat append-only pada tingkat aplikasi; koreksi dicatat sebagai movement baru.
- Perubahan stok fisik admin melalui endpoint produk menulis alasan yang sudah di-trim ke `notes`; `created_by`, delta bertanda, `stock_before`, `stock_after`, dan timestamp dicatat bersama dalam transaksi yang sama dengan perubahan produk. Perubahan nol tidak membuat movement.
- Riwayat admin dibaca dari tabel ini dengan pagination dan filter `product_id`, `movement_type`, serta rentang `created_at` kalender WITA. Tidak ada kolom atau tabel baru untuk Advanced Inventory.
- Index yang tersedia mencakup `product_id` dan `created_by`; belum ada index `created_at` atau komposit untuk sorting/filter riwayat. Query history tetap dibatasi pagination di SQL; pantau ukuran tabel dan query latency sebelum menambah index.

### 4.6 Shipping

**shipping_methods**
- `name`, `description`, `estimated_days`, `cost`, `is_active`.
- Metode awal Reguler dan Express.

**shipments**
- `order_id` unique FK, `shipping_method_id` FK.
- Snapshot penerima/alamat, `tracking_number`, `status`, `shipped_at`, `delivered_at`.
- Status: `not_shipped`, `packed`, `shipped`, `delivered`.
- Satu shipment per order untuk MVP.

### 4.7 Voucher

**vouchers**
- `code` unique, `description`, `discount_type`, `discount_value`, `minimum_purchase`, `maximum_discount`, `usage_limit`, `per_user_limit`, `starts_at`, `expires_at`, `is_active`.
- Jenis diskon: `fixed`, `percentage`. Kontrak M10: nilai diskon harus positif; persentase maksimal 100; diskon fixed tidak boleh melebihi subtotal produk; minimum pembelian memakai subtotal produk sebelum diskon dan tidak termasuk ongkir; diskon persentase dibulatkan ke bawah ke rupiah bulat. `maximum_discount` hanya membatasi diskon persentase; nilai nol berarti tanpa batas dan tidak berlaku untuk fixed.
- Kode voucher di-trim dan diubah ke uppercase sebelum pencarian/penyimpanan; keunikan dinilai setelah normalisasi. `usage_limit` dan `per_user_limit` nol berarti tidak terbatas. `starts_at` inklusif dan `expires_at` eksklusif; nilai null tidak membatasi sisi tersebut. Satu voucher berlaku untuk seluruh produk aktif yang memenuhi ketentuan dalam satu order; targeting produk/kategori tidak didukung.
- Model menormalisasi kode dan memvalidasi field/tipe serta batas nilai diskon; `VoucherEligibilityService` menghitung diskon integer dan membaca kuota `reserved` + `used` untuk preview maupun validasi checkout otoritatif. Constraint database menjamin keunikan kode tersimpan, tipe diskon yang dikenal, nilai diskon/minimum/limit nonnegatif, dan relasi redemption. Syarat nilai diskon positif, batas persentase maksimal 100%, serta kecocokan pemilik redemption dengan order ditegakkan model/service.

**voucher_redemptions**
- `voucher_id` FK, `user_id` FK, `order_id` unique NOT NULL FK, `status`, `reserved_at`, `used_at`, `released_at`. Migration `20261126130000` memeriksa redemption tanpa order, order hilang, dan ketidakcocokan pemilik sebelum mengubah `order_id` menjadi NOT NULL; migration berhenti dengan jumlah kategori masalah dan tidak menghapus atau mengisi data.
- Status: `reserved`, `used`, `released`.
- Lifecycle Voucher checkout berstatus **Implemented (M10-03B)**: kuota menghitung status `reserved` dan `used`; `released` dikecualikan. Redemption direservasi atomik dengan checkout, berubah menjadi `used` atomik dengan approval pembayaran, atau menjadi `released` atomik dengan expiry/pembatalan yang disetujui sebelum approval, termasuk rejection bukti setelah tenggat. Pembatalan yang ditolak tidak mengubah redemption. Refund setelah status `used` tidak mengembalikan kuota pada MVP. `order_id` wajib dan unik, sedangkan kesamaan `user_id` redemption dengan pemilik order divalidasi model/service dalam transaksi.

#### Production preflight untuk migration `20261126130000`

Sebelum deployment production, ambil backup yang konsisten dan ikuti prosedur maintenance/deployment proyek. Pada host production, pastikan database SQLite yang diperiksa adalah database production yang benar (jalur yang dikonfigurasi untuk `RAILS_ENV=production`, saat ini `storage/production.sqlite3`). Jalankan hanya query baca berikut dengan SQLite CLI dalam mode read-only, misalnya dari root backend:

```sh
sqlite3 -readonly storage/production.sqlite3 "SELECT COUNT(*) AS null_order_id FROM voucher_redemptions WHERE order_id IS NULL;"
sqlite3 -readonly storage/production.sqlite3 "SELECT COUNT(*) AS missing_order FROM voucher_redemptions vr LEFT JOIN orders o ON o.id = vr.order_id WHERE vr.order_id IS NOT NULL AND o.id IS NULL;"
sqlite3 -readonly storage/production.sqlite3 "SELECT COUNT(*) AS owner_mismatch FROM voucher_redemptions vr INNER JOIN orders o ON o.id = vr.order_id WHERE vr.user_id <> o.user_id;"
```

Query tersebut tidak mengubah data dan hanya menampilkan jumlah untuk tiap kategori. Jika salah satu jumlah bukan nol, hentikan deployment dan jangan jalankan migration. Rekonsiliasi harus melalui proses terpisah yang ditinjau dan disetujui; jangan menghapus redemption atau menebak/mengisi `order_id` secara otomatis. Jalankan migration hanya setelah ketiga jumlah production sama dengan nol. Migration mengulang pemeriksaan fail-closed sebagai perlindungan kedua. Hasil pemeriksaan development atau test bukan bukti kondisi database production, dan production belum dinyatakan bersih atau telah berhasil dimigrasikan sebelum operator menjalankan serta meninjau preflight tersebut.

### 4.8 Engagement

**wishlists**
- `user_id` FK; unique index memastikan satu wishlist per customer. Wishlist dibuat ketika item pertama ditambahkan, bukan oleh GET.

**wishlist_items**
- `wishlist_id` FK, `product_id` FK.
- Unique `(wishlist_id, product_id)` mencegah produk duplikat. Kedua relasi memakai foreign key dengan `RESTRICT`; item inactive tetap disimpan sampai customer menghapusnya.
- Tidak ada snapshot harga/stok dan tidak ada relasi ke inventory reservation. Harga/stok dibaca dari Product saat wishlist diminta.

**reviews**
- `user_id` FK, `product_id` FK, `order_item_id` unique FK, `rating`, `comment`, `is_visible`.
- Rating 1–5.
- Review hanya untuk order item yang memenuhi syarat pembelian; model memvalidasi user pemilik order dan kecocokan product dengan order item. `order_item_id` unique membatasi satu review per pembelian.
- `comment` nullable, teks biasa, maksimum 2.000 karakter; moderasi hanya mengubah `is_visible`, beralasan, dan mencatat actor/reason pada AuditLog dalam transaksi yang sama.
- Kuota pembuatan per customer menggunakan `auth_rate_limit_counters` dengan key HMAC user; kegagalan storage menolak pembuatan review (fail-closed). Tidak ada tabel atau migration baru.

**notifications**
- Schema saat ini: `user_id` NOT NULL FK (`ON DELETE RESTRICT`), `type` (maksimum 50 karakter), `title` (maksimum 180 karakter), `message`, `data` (teks JSON), `read_at`, `event_key` NOT NULL (maksimum 180 karakter), dan timestamps. Index terpisah tersedia pada `user_id` dan `read_at`; unique index `index_notifications_on_user_id_and_event_key` menegakkan deduplikasi dalam scope user.
- Migration `20261128090000_add_event_key_to_notifications` memvalidasi tipe historis terhadap allowlist tujuh event, berhenti sebelum perubahan jika menemukan nilai tak dikenal, lalu mengisi baris lama dengan key deterministik `legacy:<notification_id>` sebelum menetapkan NOT NULL dan unique index. Migration tidak menghapus/mengganti histori notification.
- Tipe yang diizinkan model/service: `order_created`, `payment_approved`, `payment_rejected`, `payment_expired`, `order_cancelled`, `order_shipped`, `order_completed`. Event key stabil memuat versi, tipe event, order ID, tipe dan ID sumber. `order_created` memakai order; approval/rejection memakai PaymentVerificationEvent; expiry memakai payment (sehingga expiry job dan rejection terlambat satu identitas); cancellation memakai CancellationRequest; shipped memakai shipment; completed memakai order. Prefix mencegah tabrakan ID antar-tabel. Key bukan data API.
- Backend Notifications **Implemented (M10 Notifications backend)**. Recipient customer pemilik order diturunkan dari transaksi; data hanya berisi `order_id` untuk navigasi internal. Semua list/read dibatasi ke recipient; `read_at` hanya diubah oleh endpoint mark-read dan tidak dapat dikembalikan ke unread. Tidak ada delete/cleanup otomatis atau inbox admin; retensi tetap keputusan operasional dan penghapusan akun memperhatikan FK `RESTRICT`.
- Index pagination/read-count yang lebih khusus dapat dievaluasi dengan query plan dan volume. Tidak ada index tambahan yang ditambahkan tanpa bukti kebutuhan; unique `(user_id, event_key)` adalah constraint deduplikasi yang aktif.

### 4.9 Governance

**audit_logs**
- `user_id` nullable FK, `action`, `resource_type`, `resource_id`, `ip_address`, `user_agent`, `metadata`.
- Jangan menyimpan password, token, secret, atau bukti transfer mentah.
- Retensi IP/user-agent: 90 hari (keputusan owner D2, D7). Setelah periode tersebut, data dihapus atau dianonimkan. Mekanisme cleanup harus menjaga catatan audit lainnya.

**idempotency_keys**
- `user_id` FK, `key`, `request_hash`, `response_status`, `response_body`, `resource_type`, `resource_id`, `expires_at`.
- Unique `(user_id, key)`.
- Key sama dengan payload berbeda harus ditolak.

**store_settings**
- `setting_key` unique, `setting_value`, `updated_by` FK users.
- Hanya untuk pengaturan non-rahasia.
- Secret dan credential tidak disimpan di sini.

**cancellation_requests**
- `order_id` FK, `requested_by` FK users, `reason`, `status`, `reviewed_by` FK users, `reviewed_at`, `admin_note`.
- Status: `pending`, `approved`, `rejected`.

**refunds**
- `payment_id` FK, `order_id` FK, `amount`, `reason`, `status`, `processed_by` FK users, `processed_at`, `reference_number`, `notes`.
- Status: `pending`, `processed`, `rejected`.
- Hanya admin yang mengelola refund; record refund terkait payment berstatus `paid`. Customer tidak memiliki akses API refund pada MVP.
- Refund dapat sebagian atau penuh dan beberapa record dapat terkait satu payment. Akumulasi `pending` + `processed` tidak boleh melebihi `payments.amount` yang telah diterima. `rejected` tidak mengurangi batas; pengajuan ulang menggunakan record baru.
- `processed` hanya setelah admin mengonfirmasi transfer manual dan mencatat `reference_number`. Transfer berlangsung di luar aplikasi; kegagalan transfer membiarkan record `pending` hingga diselesaikan atau ditolak dengan catatan.
- Pembuatan, pemrosesan, dan penolakan dicatat sebagai AuditLog. Kolom `processed_by` dan `processed_at` mencatat pemrosesan; aktor setiap perubahan dicatat di audit trail.
- Payment tetap `paid` selama pengembalian belum penuh; menjadi `refunded` hanya saat jumlah refund `processed` mencapai `payments.amount`. Refund tidak mengubah status order atau stok.

**refund_idempotency_keys**
- `admin_id` FK users, `payment_id` FK, `refund_id` unique FK, `key`, `request_hash` SHA-256.
- Unique `(admin_id, payment_id, key)` membatasi key per admin dan payment; panjang key maksimum 180 karakter.
- Record key, refund, dan AuditLog pembuatan disimpan dalam satu transaksi agar kegagalan tidak meninggalkan refund parsial.

## 5. Relasi utama

- User 1—N Address.
- User 1—N Order.
- User 1—N AuthRateLimitCounter (via rate limiter).
- User 1—1 Cart aktif.
- Cart 1—N CartItem.
- Product 1—N ProductImage.
- Category 1—N Product.
- Order 1—N OrderItem.
- Order 1—1 Payment.
- Payment 1—N PaymentProof.
- Payment 1—N PaymentVerificationEvent.
- Order 1—N InventoryReservation.
- Product 1—N InventoryReservation.
- Product 1—N InventoryMovement.
- Order 1—1 Shipment (MVP).
- Order 1—N CancellationRequest secara historis; kebijakan aplikasi membatasi permintaan aktif.
- Payment 1—N Refund.
- Voucher 1—N VoucherRedemption.
- User 1—1 Wishlist.
- Wishlist 1—N WishlistItem.
- Product 1—N Review.
- User 1—N Notification.
- JwtRevocation 1—1 (standalone, via jti unique index).

Semua FK harus memiliki kebijakan delete yang mempertahankan histori transaksi. Jangan memakai cascade delete secara membabi buta pada order, payment, proof, movement, refund, dan audit.

## 6. Aturan transaksi

### 6.1 Riwayat verifikasi pembayaran

M7 menambahkan tabel `payment_verification_events` yang menyimpan payment, bukti yang diputuskan, admin, keputusan (`approved`/`rejected`), alasan, dan waktu. Field `payments.verified_by`, `verified_at`, serta `rejection_reason` tetap menjadi snapshot keputusan terakhir; event menjadi histori append-only.

### Checkout
Dalam transaksi:
1. Validasi user, alamat, cart, produk aktif.
2. Ambil harga dari database.
3. Validasi stok tersedia.
4. Hitung subtotal, diskon, ongkir, total.
5. Buat order dan item snapshot.
6. Buat payment `pending`.
7. Buat reservation `reserved`.
8. Jika `voucher_code` dipakai, backend menormalisasi kode, memvalidasi ulang eligibility dan kuota secara otoritatif dalam transaksi sebelum membuat redemption `reserved`; preview sebelumnya tidak menahan kuota.
9. Simpan deadline 12 jam.
10. Simpan hasil idempotency.
11. Commit.

Concurrency harus diuji. SQLite satu writer aktif; gunakan transaksi singkat dan strategi serialisasi yang benar.
### Bukti pembayaran

- Upload sebelum deadline.
- Payment menjadi `waiting_verification`.
- Reservation tetap ditahan selama pemeriksaan.
- Admin approve/reject.
- Rejection dan resubmission mengikuti tenggat yang berlaku.
- Lifecycle tenggat bukti pembayaran backend (M10-02A): **Implemented**. Batas 12 jam adalah tenggat upload customer, bukan waktu pemeriksaan admin. Bukti tepat waktu mempertahankan reservasi ketika masih menunggu pemeriksaan dan dapat disetujui setelah tenggat jika state payment/order masih memenuhi syarat. Rejection sebelum tenggat mengizinkan upload ulang hanya sampai tenggat awal. Rejection setelah tenggat mengubah proof menjadi `rejected`, payment menjadi `expired`, order menjadi `cancelled`, dan melepas reservasi stok serta redemption `reserved` bila ada. Bukti yang belum diperiksa tidak otomatis ditolak atau kedaluwarsa.
- Approval, rejection, expiry, dan cancellation membaca ulang state terkini dalam transaksi SQLite yang diserialisasi. Rejection setelah tenggat mencakup perubahan proof/payment/order, pelepasan reservation, `PaymentVerificationEvent`, dan `AuditLog`; kegagalan event atau audit membatalkan perubahan database dalam transaksi tersebut. Payment `paid` tidak dapat berubah kembali menjadi `rejected` atau `expired`.
- Risiko follow-up: file bukti ditulis ke filesystem sebelum record database sehingga rollback dapat meninggalkan file privat yatim. SQLite lock yang melewati busy timeout 5 detik dapat menggagalkan request/job; retry generik belum ditambahkan. Test interleaving tidak mencakup setiap kemungkinan lock failure atau assertion jumlah AuditLog untuk seluruh interleaving.
- SLA verifikasi admin belum ditetapkan dan harus menjadi kebijakan operasional.
- Retensi bukti pembayaran: 1 tahun setelah transaksi selesai (keputusan owner D7). Setelah periode tersebut, file bukti dihapus atau dianonimkan.

### Approval pembayaran
Dalam transaksi atomik:
- Validasi payment/order belum diproses.
- Approval setelah tenggat unggah hanya diizinkan untuk bukti yang diunggah tepat waktu dan payment yang masih `waiting_verification`; status terkini diperiksa dalam transaksi. Payment `paid` tidak dapat ditolak atau di-expire.
- Payment menjadi `paid`.
- Kurangi `stock_on_hand` dan `reserved_stock`.
- Reservation menjadi `converted`.
- Buat inventory movement.
- Voucher redemption yang terkait menjadi `used`.
- Order menjadi `processing`.
- Buat AuditLog sesuai aturan transaksi. Payment approval membuat event `payment_approved` Notification untuk customer dalam transaksi yang sama; notification bukan pengganti AuditLog.

### Expiry
- Jika tidak ada proof sebelum 12 jam: payment `expired`, order `cancelled`, reservation dan voucher redemption `released`.
- **Implemented (M10-02A):** bukti tepat waktu yang masih menunggu pemeriksaan mencegah expiry otomatis setelah tenggat. Jika admin menolaknya setelah tenggat, transaksi rejection meng-expire payment/order dan melepas stok serta redemption `reserved` bila ada. Penolakan sebelum tenggat tidak mengulang tenggat; payment yang sudah `paid` tidak diubah ke `rejected` atau `expired`.
- Transaksi approval, rejection, expiry, dan cancellation membaca/memvalidasi status terkini sebelum transisi. Perubahan status payment/order dan konversi/pelepasan reservation dilakukan atomik satu kali pada lifecycle terkait.
- Khusus rejection setelah tenggat, update payment/proof/order, pelepasan inventory reservation, perubahan voucher redemption ke `released` bila ada, `PaymentVerificationEvent`, dan `AuditLog` berada dalam transaksi database yang sama. Kegagalan menyimpan event atau audit me-roll back seluruh perubahan database tersebut.
- Job harus idempotent dan memeriksa status terbaru sebelum perubahan.

### Cancellation/refund
- Cancellation request diputuskan admin.
- Jika disetujui, order `cancelled`.
- Reservation yang belum dikonversi dilepas.
- Refund manual hanya dibuat admin untuk payment `paid`; batas transaksional menghitung refund `pending` + `processed` terhadap jumlah payment yang diterima. Refund `rejected` tidak dihitung.
- Refund `processed` hanya setelah admin mengonfirmasi transfer manual dan mencatat referensi transfer. Pembuatan, pemrosesan, dan penolakan refund serta perubahan status payment terkait dicatat atomik bersama AuditLog.
- Payment tetap `paid` pada refund parsial dan berubah menjadi `refunded` hanya setelah seluruh jumlah payment dikembalikan melalui refund `processed`. Refund tidak mengubah status order atau stok.
- Jangan otomatis mengembalikan stok barang yang telah dikirim.
### Completion

- Job memeriksa `shipped_at` dan status order.
- Selesaikan setelah tujuh hari jika masih memenuhi syarat.
- Jangan menyelesaikan order yang sudah berubah status atau memiliki sengketa aktif yang tercatat.
- Fitur dispute/sengketa tidak termasuk dalam MVP (keputusan owner D8). Auto-completion tidak memiliki exception handling untuk sengketa. Pesanan yang sedang disengketakan tidak dapat ditahan melalui mekanisme dispute yang belum tersedia. Evaluasi fitur dispute pada milestone berikutnya.

### Reporting and advanced analytics data

M9 dashboard dan report memakai data transaksi yang sudah tersimpan: `orders.created_at`, `payments.verified_at` dengan status pembayaran yang memenuhi definisi laporan, `refunds.processed_at`, snapshot `order_items`, serta snapshot stok dan inventory movements. Perbandingan periode M10 yang disetujui dapat menggunakan sumber dan definisi metrik tersebut serta menghitung periode kalender sebelumnya pada WITA; cakupan ini tidak memerlukan tabel atau perubahan schema baru. Sistem tidak menyediakan histori transisi status order/payment yang lengkap untuk merekonstruksi status historis, sehingga analitik tersebut berada di luar kontrak. Tidak ada index baru yang ditetapkan: sebelum optimasi schema, periksa query aktual dengan `EXPLAIN QUERY PLAN` dan ukur pada volume data representatif; jangan menyimpulkan kebutuhan index hanya dari nama kolom atau database test kecil.

## 7. Constraint dan index

Unique:
- `users.email`
- `categories.slug`
- `products.slug`
- `products.sku`
- `orders.order_number`
- `payments.order_id`
- `shipments.order_id`
- `vouchers.code`
- `idempotency_keys(user_id, key)`
- `cart_items(cart_id, product_id)`
- `wishlist_items(wishlist_id, product_id)`
- `inventory_reservations(order_id, product_id)`
- `reviews.order_item_id`
- `auth_rate_limit_counters.key`
- `jwt_revocations.jti`

Check:
- Harga, diskon, ongkir, total, stok, dan quantity tidak negatif.
- Quantity > 0.
- Rating 1–5.
- `reserved_stock <= stock_on_hand`.
- Nominal refund positif; untuk payment `paid`, akumulasi refund `pending` + `processed` tidak melebihi pembayaran diterima. Batas agregat divalidasi dalam transaksi karena tidak dapat dijamin oleh check constraint satu baris.

Index:
- Foreign keys.
- Order by user/status/created_at.
- Payment by status.
- Reservation by status/expiry.
- Product by category/active.
- Shipment by status.
- Notification by user/read_at.
- Refund by payment/status.
- AuthRateLimitCounter by expires_at.
- JwtRevocation by expires_at.
- PaymentVerificationEvent by payment_id, admin_id, payment_proof_id.

## 8. Keamanan, privasi, backup

- Query melalui ORM/parameterized query.
- Authorization dan ownership check di backend.
- Private storage untuk payment proof.
- Backup terlindungi dan dienkripsi pada media penyimpanan.
- Uji restore berkala.
- Log tidak menyimpan rahasia.
- Retensi data ditentukan sebelum produksi.
- Data pribadi ditangani sesuai ketentuan perlindungan data yang berlaku.
- SQLite bukan database multi-instance; evaluasi PostgreSQL bila kebutuhan meningkat.

### Kebijakan retensi data (keputusan owner D7)

| Kategori | Periode retensi | Keterangan |
|----------|-----------------|------------|
| IP address / user-agent (`audit_logs`) | 90 hari | Dihapus atau dianonimkan setelah periode. Mekanisme cleanup menjaga catatan audit lainnya. |
| Bukti pembayaran (`payment_proofs`) | 1 tahun setelah transaksi selesai | File bukti dihapus atau dianonimkan setelah periode. |
| Audit log transaksi | 2 tahun | Catatan audit sistem pertahankan untuk keperluan investigasi. |
| Data pelanggan | Selama akun aktif | Setelah penghapusan akun, evaluasi kewajiban retensi transaksi dan hukum. |

Periode ini adalah kebijakan awal proyek yang harus ditinjau terhadap regulasi dan kebutuhan bisnis sebelum production — tidak diklaim sebagai kepastian kepatuhan hukum.

## 9. M8 schema decision

M8 uses the existing `orders`, `shipments`, `shipping_methods`, `cancellation_requests`, `inventory_reservations`, `inventory_movements`, `products`, and `audit_logs` tables. No migration is required. Audit logs provide the baseline shipment and cancellation history; no shipment-events table is added.

## 10. Rails implementation notes

- Gunakan migrations.
- Tambahkan foreign key, unique index, dan check constraint pada database.
- Validasi model melengkapi, bukan menggantikan, constraint database.
- Gunakan service object untuk checkout, payment approval, cancellation, refund, dan inventory bila kompleksitasnya memerlukan.
- Hindari callback tersembunyi untuk transaksi lintas tabel.
- Uji migration pada development dan test.
- Perubahan schema harus memperbarui dokumen ini.

## 10. Required tests

- Concurrent checkout tidak oversell.
- Idempotency mencegah order duplikat.
- Payment approval tidak double-decrement.
- Reservation tidak double-release.
- Voucher limit tidak terlampaui.
- Customer tidak dapat mengakses data customer lain.
- Refund tidak melebihi dana diterima.
- File proof privat.
- Scheduled jobs idempotent.
- Rollback menjaga konsistensi jika langkah transaksi gagal.
