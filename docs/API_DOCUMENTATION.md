# API Documentation
## Sistem Informasi Penjualan UMKM

**Versi:** 1.1\
**Path prefix:** tidak ada; path di bawah relatif terhadap host API.\
**Format request:** JSON untuk endpoint JSON; upload gambar katalog dan bukti pembayaran menggunakan `multipart/form-data`.\
**Format response:** JSON untuk endpoint JSON; unduhan gambar katalog dan bukti pembayaran mengirim file/binary.\
**Mata uang:** integer rupiah. Timestamp menggunakan ISO 8601 UTC.

Dokumen ini memisahkan endpoint yang tersedia dari aturan bisnis dan fitur yang belum tersedia. Endpoint berstatus **Implemented** hanya jika route dan action terkait ada di aplikasi. Fitur yang disebut di PRD tetapi belum memiliki route/action tidak dapat dipanggil sebagai endpoint.

## 1. Konvensi API

Response JSON sukses menggunakan `success: true`, `data`, dan biasanya `message`. Error menggunakan `success: false` dan objek `error` berisi `code`, `message`, serta `details`.

Endpoint privat memakai `Authorization: Bearer <token>`. Role requirement ditulis pada setiap endpoint. Registrasi publik hanya menghasilkan user ber-role customer.

Frontend saat ini menyimpan JWT pada `localStorage` dengan key `umkm_token` dan mengirimnya melalui Authorization header. JavaScript pada origin yang sama, termasuk script yang berjalan akibat XSS, dapat membaca token tersebut. Token dapat disalahgunakan sampai kedaluwarsa atau dicabut. React meng-escape teks interpolasi secara default, tetapi itu bukan perlindungan XSS menyeluruh. Tidak ada klaim bahwa localStorage aman atau bahwa CSP/sanitizer khusus sudah diterapkan.

## 2. Implemented API

Inventaris ini mencakup **89 route/action aplikasi** yang dideklarasikan di `backend/config/routes.rb`, tidak termasuk catch-all framework untuk path yang tidak cocok; jumlah ini bukan seluruh route runtime yang dapat ditambahkan Rails atau engine/framework. Setiap baris menyebut action tujuan dan status endpoint.

### 2.1 Health

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/health` | `HealthCheckController#index` | Publik | Implemented | Health check aplikasi; JSON berisi status `ok`. |
| GET | `/up` | `Rails::HealthController#show` | Publik | Implemented | Rails health endpoint. |

### 2.2 Authentication

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| POST | `/auth/register` | `AuthController#register` | Publik | Implemented | Menerima `name`, `email`, `password`, `password_confirmation`; membuat customer dan mengembalikan token serta user. Rate limited. |
| POST | `/auth/login` | `AuthController#login` | Publik | Implemented | Menerima `email` dan `password`; mengembalikan token serta user bila kredensial valid. Rate limited. |
| DELETE | `/auth/logout` | `AuthController#logout` | JWT valid | Implemented | Mencabut token saat ini. |
| GET | `/auth/me` | `AuthController#me` | JWT valid | Implemented | Mengembalikan user saat ini. |
| PATCH | `/auth/profile` | `AuthController#update_profile` | JWT valid, user aktif | Implemented | Hanya field `name` yang diizinkan untuk diubah. |
| GET | `/auth/admin` | `AuthController#admin_only` | Admin | Implemented | Memeriksa akses admin dan mengembalikan role. |
| GET | `/auth/customer` | `AuthController#customer_only` | Customer | Implemented | Memeriksa akses customer dan mengembalikan role. |

Tidak ada route untuk forgot/reset password saat ini.

### 2.3 Customer profile and addresses

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/customer/addresses` | `AddressesController#index` | Customer | Implemented | Mengembalikan alamat milik customer saat ini. |
| POST | `/customer/addresses` | `AddressesController#create` | Customer | Implemented | Membuat alamat untuk customer saat ini. Field yang diterima: `recipient_name`, `phone`, `address_line`, `province`, `city`, `district`, `postal_code`, `notes`, `is_default`. |
| PATCH | `/customer/addresses/:id` | `AddressesController#update` | Customer pemilik alamat | Implemented | Memperbarui field alamat yang diizinkan; `user_id` tidak diterima dari client. |
| DELETE | `/customer/addresses/:id` | `AddressesController#destroy` | Customer pemilik alamat | Implemented | Menghapus alamat. Jika alamat itu default, controller memilih alamat lain milik user yang sama bila tersedia. |
| GET | `/customer/notifications` | `Customer::NotificationsController#index` | Customer | Implemented (M10 Notifications backend) | Daftar milik current user dengan pagination, filter `status=all|read|unread`, dan unread count. |
| PATCH | `/customer/notifications/read-all` | `Customer::NotificationsController#mark_all_read` | Customer | Implemented (M10 Notifications backend) | Menandai seluruh notification unread milik current user sebagai read; idempotent. |
| PATCH | `/customer/notifications/:id/read` | `Customer::NotificationsController#mark_read` | Customer pemilik notification | Implemented (M10 Notifications backend) | Menandai notification sendiri sebagai read; foreign/missing ID sama-sama 404. |
| GET | `/customer/wishlist` | `Customer::WishlistsController#show` | Customer | Implemented (M10 Wishlist) | Mengembalikan item wishlist current user dan data katalog terkini. Jika wishlist belum dibuat, `items` kosong tanpa membuat row. Produk inactive tetap muncul sebagai unavailable. |
| POST | `/customer/wishlist/items` | `Customer::WishlistsController#create_item` | Customer | Implemented (M10 Wishlist) | Menerima hanya `product_id` positif. Produk aktif baru menghasilkan 201; produk duplikat menghasilkan 200 dan item yang sama. Wishlist pertama dan item dibuat dalam satu transaksi. |
| DELETE | `/customer/wishlist/items/:id` | `Customer::WishlistsController#destroy_item` | Customer pemilik item | Implemented (M10 Wishlist) | Menghapus item milik current user dengan 204. Item yang tidak ditemukan atau milik customer lain menghasilkan 404. |
| GET | `/customer/reviews/eligible` | `Customer::ReviewsController#eligible` | Customer | Implemented (M10 Reviews) | Item milik customer yang order-nya completed dan payment-nya paid/verified, serta belum memiliki review. Mendukung pagination. |
| GET | `/customer/reviews` | `Customer::ReviewsController#index` | Customer | Implemented (M10 Reviews) | Daftar review milik current user untuk menampilkan status dan mengedit review visible. Mendukung pagination. |
| POST | `/customer/order-items/:order_item_id/review` | `Customer::ReviewsController#create` | Customer pemilik order item | Implemented (M10 Reviews) | Membuat satu review untuk item yang memenuhi syarat; rating integer 1–5 dan komentar opsional maksimal 2.000 karakter. Maksimum 5 pembuatan per customer per jam. |
| PATCH | `/customer/reviews/:id` | `Customer::ReviewsController#update` | Customer pemilik review visible | Implemented (M10 Reviews) | Hanya rating dan komentar yang dapat diubah; review hidden tidak dapat diedit. Tidak ada hard-delete. |

Endpoint Wishlist memakai envelope `{ success, data, message }`. `GET` menghasilkan `data.items` (array kosong bila belum ada wishlist). `POST` sukses mengembalikan `data.item` dengan ID item, waktu penambahan, status `available`, dan produk berisi nama, slug, SKU, deskripsi, gambar katalog, harga dan stok terkini, serta status aktif. Response tidak memuat ID user/wishlist, email, atau data customer lain. `product_id` hilang atau bukan bilangan bulat positif menghasilkan HTTP 400 `INVALID_REQUEST`; produk tidak ditemukan menghasilkan HTTP 404 `PRODUCT_NOT_FOUND`; produk atau kategori nonaktif menghasilkan HTTP 422 `PRODUCT_UNAVAILABLE`. Akses tanpa token menghasilkan 401 dan role selain customer 403. Semua query dan mutasi dibatasi ke current user; tidak tersedia endpoint admin.

#### Notifications

Ketiga endpoint customer Notifications di atas sudah tersedia pada backend; halaman/inbox frontend masih belum tersedia. Akses memerlukan customer terautentikasi (401 tanpa autentikasi, 403 role lain). Semua operasi membaca/memperbarui melalui `current_user.notifications`; foreign dan missing notification ID sama-sama 404. GET menerima `page` (default 1), `per_page` (default 20, maksimum 100), dan `status` (`all` default, `read`, atau `unread`); urutan `created_at DESC, id DESC`. Respons sukses memakai envelope `{ success, data, message }`; item hanya berisi `id`, `type`, `title`, `message`, `data`, `read_at`, dan `created_at`, tidak mengungkap `user_id` atau `event_key`. Data navigasi berisi `order_id` hanya bila order tersebut dimiliki penerima; jika tidak, data kosong. `unread_count` mencakup seluruh notifikasi unread milik customer, independen dari filter/halaman. Parameter invalid menghasilkan HTTP 422 dengan kode `NOTIFICATION_PAGINATION_INVALID` atau `NOTIFICATION_STATUS_INVALID`. Mark-one mempertahankan waktu read pertama dan mengabaikan field body; mark-all mengembalikan jumlah yang diperbarui serta unread count 0. Tidak ada endpoint delete atau pengembalian ke unread.

Event backend dibuat hanya dari transisi bisnis yang berhasil, bukan dari endpoint request semata: `order_created`, `payment_approved`, `payment_rejected`, `payment_expired`, `order_cancelled`, `order_shipped`, dan `order_completed`. Payment rejection berulang setelah upload ulang adalah event berbeda; expiry job dan rejection terlambat untuk payment yang sama berbagi satu event identity. Insert notification atomik dengan transaksi bisnis; targeted unique index `(user_id, event_key)` mencegah duplikasi saat retry/interleaving. Kegagalan penyimpanan notification membatalkan transisi terkait. Tidak ada email/SMS/push, admin inbox, scheduled job, atau notification delete API pada MVP.

#### Reviews

Semua endpoint customer memakai envelope `{ success, data, message }`, mewajibkan customer terautentikasi (401 tanpa autentikasi, 403 role lain), dan membatasi resource melalui current user. `GET /customer/reviews/eligible` hanya menampilkan order item milik customer pada order `completed` dengan payment `paid` dan `verified_at` terisi yang belum memiliki review. `GET /customer/reviews` hanya menampilkan review milik current user. Keduanya mengembalikan pagination di dalam `data`.

`POST /customer/order-items/:order_item_id/review` menerima hanya `rating` integer dan `comment` string opsional. Rating di luar 1–5 atau komentar lebih dari 2.000 karakter menghasilkan HTTP 422 `VALIDATION_ERROR`; tipe JSON yang salah menghasilkan HTTP 400 `INVALID_REQUEST`; order item asing/tidak ditemukan menghasilkan 404 `ORDER_ITEM_NOT_FOUND`; order/payment belum eligible menghasilkan 422 `REVIEW_NOT_ELIGIBLE`; review duplikat menghasilkan 409 `REVIEW_ALREADY_EXISTS`. Maksimum 5 review baru per customer per jam; setelah batas terlampaui API mengembalikan HTTP 429 `REVIEW_RATE_LIMITED` dan header `Retry-After`. Jika storage rate limit tidak tersedia, pembuatan gagal tertutup dengan HTTP 503 `REVIEW_RATE_LIMIT_UNAVAILABLE`.

`PATCH /customer/reviews/:id` hanya mengubah rating/comment review visible milik current user; review foreign atau hidden menghasilkan 404 `REVIEW_NOT_FOUND`. Tidak ada endpoint delete. Respons customer memuat snapshot identitas produk dari order item, rating, komentar, status visibilitas, dan waktu; tidak memuat email atau identitas customer lain.

Endpoint publik `GET /products/:slug/reviews` hanya tersedia untuk produk dan kategori aktif. Response `data.product` berisi `slug`, `rating_average`, dan `rating_count`; `data.reviews` hanya memuat review visible dengan rating, komentar, waktu, `verified_purchase`, dan label anonim “Pembeli terverifikasi”; `data.pagination` membatasi page size maksimum 100. Review dari akun yang kemudian nonaktif tetap tampil dan dihitung dengan label anonim. Produk/kategori nonaktif menghasilkan 404 `PRODUCT_NOT_FOUND`. Konten komentar dikirim sebagai teks biasa dan client wajib merendernya sebagai teks, bukan HTML.

`GET /admin/reviews` dan `PATCH /admin/reviews/:id` admin-only (401 tanpa autentikasi, 403 untuk customer). Daftar mendukung pagination dan filter `visibility=visible|hidden` serta `product_id`; response tidak memuat PII customer. PATCH hanya menerima boolean `is_visible` dan `reason` wajib (teks nonblank, maksimum 2.000 karakter); input invalid menghasilkan 422 `VALIDATION_ERROR`. Perubahan visibilitas dan AuditLog actor/reason dilakukan atomik. Tidak ada hard-delete review.

Database menegakkan maksimal satu alamat default per user melalui partial unique index. Alamat transaksi disalin sebagai snapshot saat checkout; perubahan alamat setelah checkout tidak mengubah snapshot order.

Jika user belum memiliki alamat, alamat pertama menjadi default kecuali request secara eksplisit mengirim `is_default: false`. Menetapkan alamat lain sebagai default mengganti default sebelumnya dalam scope user yang sama. Jika alamat default dihapus, alamat lain milik user tersebut dipilih bila masih ada.

### 2.4 Catalog

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/categories` | `CategoriesController#index` | Publik | Implemented | Daftar kategori aktif. |
| GET | `/categories/:slug` | `CategoriesController#show` | Publik | Implemented | Detail kategori aktif dan produk aktif di dalamnya. |
| GET | `/products` | `ProductsController#index` | Publik | Implemented | Daftar produk/kategori aktif. Query yang didukung: `q`, `category`, `page`, `per_page`; ukuran halaman dibatasi 50. |
| GET | `/products/:slug` | `ProductsController#show` | Publik | Implemented | Detail produk aktif. |
| GET | `/products/:slug/images/:image_id` | `ProductsController#image` | Publik | Implemented | Mengirim konten gambar katalog (bukan JSON) setelah pemeriksaan file. |
| GET | `/products/:slug/reviews` | `ProductReviewsController#index` | Publik | Implemented (M10 Reviews) | Hanya untuk produk/kategori aktif; mengembalikan aggregate rating dan review visible terbaru dengan pagination. Identitas publik anonim. |
| GET | `/shipping-methods` | `ShippingMethodsController#index` | Customer | Implemented | Daftar metode pengiriman aktif untuk checkout. |

### 2.5 Cart and checkout

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/cart` | `CartController#index` | Customer | Implemented | Mengembalikan cart milik user saat ini. |
| POST | `/cart/items` | `CartController#create_item` | Customer | Implemented | Menerima `product_id` dan `quantity`; produk harus aktif dan stok tersedia. |
| PATCH | `/cart/items/:id` | `CartController#update_item` | Customer pemilik item | Implemented | Mengubah `quantity`; memeriksa status produk dan stok tersedia. |
| DELETE | `/cart/items/:id` | `CartController#destroy_item` | Customer pemilik item | Implemented | Menghapus item dari cart milik user saat ini. |
| DELETE | `/cart/items` | `CartController#clear` | Customer | Implemented | Mengosongkan cart milik user saat ini. |
| POST | `/customer/vouchers/validate` | `Customer::VouchersController#validate` | Customer | Implemented | Preview diskon pada cart milik customer saat ini; tidak mereservasi kuota atau mengubah cart/transaksi. |
| POST | `/checkout` | `CheckoutController#create` → `CheckoutService#call` | Customer | Implemented | Menerima `address_id`, `shipping_method_id`, `customer_notes` opsional, dan `voucher_code` opsional; wajib header `Idempotency-Key`. Harga dan diskon dihitung backend; response order menyertakan snapshot diskon dan kode voucher. |

Checkout memverifikasi metode pengiriman aktif, mencari alamat melalui association user saat ini, dan mencari cart dengan `user_id` user tersebut. Produk serta kategori harus aktif, kuantitas harus positif, dan stok tersedia diperiksa serta direservasi dalam transaksi. Checkout membuat order, item order, snapshot nama/SKU/harga dan snapshot penerima/alamat, payment `pending` dengan metode `manual_transfer`, serta reservation dan movement stok; kemudian cart dikosongkan. Deadline pembayaran adalah 12 jam. Harga, subtotal, diskon, ongkir, dan total dari client tidak diterima; diskon dihitung backend. `voucher_code` boleh tidak dikirim atau berupa string kosong/whitespace (semuanya berarti tanpa voucher); nilai eksplisit non-string menghasilkan HTTP 400 `INVALID_REQUEST`. Kode nonblank dinormalisasi trim + uppercase. Jika voucher dipakai, kuota divalidasi ulang dan redemption `reserved` dibuat dalam transaksi checkout yang sama.

Idempotency key yang sama dengan payload sama mengulang hasil tersimpan; payload berbeda menghasilkan HTTP 409 `IDEMPOTENCY_CONFLICT`. Kegagalan checkout me-roll back record idempotency baru bersama seluruh transaksi.

### 2.6 Orders

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/customer/orders` | `OrdersController#index` | Customer | Implemented | Daftar order milik user saat ini, termasuk snapshot `discount_amount` dan `voucher_code`, item, payment, shipment, cancellation requests, dan payment instructions yang tersedia. |
| GET | `/customer/orders/:id` | `OrdersController#show` | Pemilik order | Implemented | Detail order milik user saat ini dengan snapshot `discount_amount` dan `voucher_code`. Data payment, shipment, cancellation, dan instruksi pembayaran terdapat dalam response; tidak ada endpoint GET payment terpisah pada customer order. |
| GET | `/admin/orders` | `Admin::OrdersController#index` | Admin | Implemented | Daftar order; mendukung filter `status` dan pencarian `q` pada nomor order. |
| GET | `/admin/orders/:id` | `Admin::OrdersController#show` | Admin | Implemented | Detail order. |

Snapshot item dan alamat disimpan pada order agar histori tidak mengikuti perubahan katalog atau alamat berikutnya.

### 2.7 Payments and payment proof

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| POST | `/customer/orders/:order_id/payment-proof` | `PaymentsController#upload_proof` | Pemilik order | Implemented | `multipart/form-data`, field `proof`; order harus `awaiting_payment`, payment `pending`/`rejected`, deadline belum lewat, dan tidak ada cancellation pending. Mengubah payment menjadi `waiting_verification`. |
| GET | `/customer/orders/:order_id/payment-proofs/:proof_id` | `PaymentsController#proof` | Pemilik order | Implemented | Mengirim file bukti secara privat setelah ownership check. |
| GET | `/admin/payments` | `Admin::PaymentsController#index` | Admin | Implemented | Daftar payment; query `status` tersedia dan default-nya `waiting_verification`. |
| GET | `/admin/payments/:id` | `Admin::PaymentsController#show` | Admin | Implemented | Detail payment, order, bukti, dan riwayat verifikasi. |
| GET | `/admin/payments/:id/proofs/:proof_id` | `Admin::PaymentsController#proof` | Admin | Implemented | Mengirim file bukti secara privat. URL dalam response admin adalah endpoint terotorisasi, bukan URL publik permanen. |
| POST | `/admin/payments/:id/approve` | `Admin::PaymentsController#approve` | Admin | Implemented | Memverifikasi payment dan memproses perubahan order/reservation secara transaksional. |
| POST | `/admin/payments/:id/reject` | `Admin::PaymentsController#reject` | Admin | Implemented | Menolak bukti; menerima `reason`. |
| GET | `/admin/refunds` | `Admin::RefundsController#index` | Admin | Implemented | Daftar refund; filter `status` opsional (`pending`, `processed`, `rejected`). |
| GET | `/admin/refunds/:id` | `Admin::RefundsController#show` | Admin | Implemented | Detail satu refund. |
| POST | `/admin/payments/:payment_id/refunds` | `Admin::RefundsController#create` | Admin | Implemented | Wajib header `Idempotency-Key` (1–180 karakter) dan body `refund.amount` serta `refund.reason`; hanya payment `paid`, membuat record `pending`. Key sama dalam scope admin+payment dengan payload sama me-replay refund; payload berbeda menghasilkan HTTP 409 `REFUND_IDEMPOTENCY_CONFLICT`. |
| POST | `/admin/refunds/:id/process` | `Admin::RefundsController#mark_processed` | Admin | Implemented | Body `refund.reference_number` wajib dan `refund.notes` opsional; hanya setelah admin mengonfirmasi transfer manual. |
| POST | `/admin/refunds/:id/reject` | `Admin::RefundsController#reject` | Admin | Implemented | Body `refund.notes` wajib; hanya refund `pending` yang dapat ditolak. |

Bukti pembayaran divalidasi berdasarkan ukuran, ekstensi, dan MIME type hasil deteksi. Ukuran maksimal 5 MB; format yang diterima JPG/JPEG, PNG, atau WEBP. Upload memakai `multipart/form-data`, field `proof`. Upload bukti bukan konfirmasi dana diterima; payment baru dianggap `paid` setelah admin menyetujui bukti.

Payment states yang dikenal model: `pending`, `waiting_verification`, `paid`, `rejected`, `expired`, `refunded`. Proof states: `submitted`, `approved`, `rejected`. Route approval/rejection hanya menangani verifikasi payment/proof; tidak ada gateway pembayaran.

Refund hanya dapat dikelola admin; tidak ada endpoint refund customer. Pembuatan membatasi jumlah refund `pending` + `processed` pada jumlah payment diterima; refund `rejected` tidak dihitung. Header `Idempotency-Key` wajib; key disimpan secara persisten dalam scope admin+payment. Pengulangan dengan payload sama mengembalikan refund awal tanpa membuat refund atau AuditLog baru, sedangkan penggunaan ulang dengan payload berbeda mengembalikan HTTP 409 `REFUND_IDEMPOTENCY_CONFLICT`. Key kosong atau lebih dari 180 karakter ditolak. Refund parsial menjaga payment tetap `paid`; payment menjadi `refunded` hanya jika total refund `processed` mencapai seluruh jumlah payment. Pemrosesan wajib mencatat referensi transfer setelah dana dikembalikan manual. Pembuatan, pemrosesan, dan penolakan dicatat dalam AuditLog. Refund tidak mengubah order atau stok.

### 2.8 Cancellation

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/customer/orders/:order_id/cancellation-requests` | `CancellationRequestsController#index` | Pemilik order | Implemented | Daftar cancellation request pada order milik user. |
| POST | `/customer/orders/:order_id/cancellation-requests` | `CancellationRequestsController#create` | Pemilik order | Implemented | Menerima `reason`; membuat request jika aturan eligibility terpenuhi. |
| GET | `/admin/cancellation-requests` | `Admin::CancellationRequestsController#index` | Admin | Implemented | Daftar request; query `status` opsional, default `pending`. |
| POST | `/admin/cancellation-requests/:id/approve` | `Admin::CancellationRequestsController#approve` | Admin | Implemented | Menyetujui request dan melepas reservation terkait dalam transaksi. |
| POST | `/admin/cancellation-requests/:id/reject` | `Admin::CancellationRequestsController#reject` | Admin | Implemented | Menolak request; menerima `admin_note`. |

Pengajuan mensyaratkan order `awaiting_payment`, deadline belum lewat, tidak ada cancellation yang masih pending, dan payment berstatus `pending`, `rejected`, atau `waiting_verification`. `cancelled` bukan status eligible. Bila request disetujui saat payment menunggu verifikasi, payment dan proof submitted ditolak. Refund bukan bagian otomatis dari endpoint cancellation.

### 2.9 Shipping

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| POST | `/admin/orders/:order_id/shipments` | `Admin::ShipmentsController#create` | Admin | Implemented | Membuat shipment untuk order eligible. |
| PATCH | `/admin/shipments/:id/pack` | `Admin::ShipmentsController#pack` | Admin | Implemented | Mengubah shipment dari `not_shipped` menjadi `packed`. |
| PATCH | `/admin/shipments/:id/ship` | `Admin::ShipmentsController#ship` | Admin | Implemented | Menerima `tracking_number`; mengirim shipment dan mengubah order menjadi `shipped`. |
| PATCH | `/admin/shipments/:id/deliver` | `Admin::ShipmentsController#deliver` | Admin | Implemented | Menandai shipment `delivered`. |
| GET | `/admin/shipping-methods` | `Admin::ShippingMethodsController#index` | Admin | Implemented | Daftar seluruh metode, termasuk yang nonaktif. |
| POST | `/admin/shipping-methods` | `Admin::ShippingMethodsController#create` | Admin | Implemented | Menerima field top-level `name`, `description`, `estimated_days`, `cost`, dan `is_active`; membuat metode baru. |
| PATCH | `/admin/shipping-methods/:id` | `Admin::ShippingMethodsController#update` | Admin | Implemented | Memperbarui field yang diizinkan. Deaktivasi menggunakan `is_active: false`; nama tidak dapat diubah setelah metode dirujuk order atau shipment. Tidak ada endpoint hard-delete. |

Shipment hanya dibuat untuk order `processing` dengan payment `paid`; maksimal satu shipment per order. Transisi shipment diperiksa oleh service. Pengiriman dikelola manual; tidak ada integrasi courier API. Informasi shipment tersedia pada response detail order customer dan admin.

### 2.10 Admin catalog and payment settings

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/categories` | `Admin::CategoriesController#index` | Admin | Implemented | Daftar kategori. |
| POST | `/admin/categories` | `Admin::CategoriesController#create` | Admin | Implemented | Membuat kategori dengan atribut yang diizinkan controller. |
| PATCH | `/admin/categories/:id` | `Admin::CategoriesController#update` | Admin | Implemented | Memperbarui kategori. |
| GET | `/admin/products` | `Admin::ProductsController#index` | Admin | Implemented | Daftar produk; mendukung `category_id` dan `q`. |
| POST | `/admin/products` | `Admin::ProductsController#create` | Admin | Implemented | Membuat produk. |
| PATCH | `/admin/products/:id` | `Admin::ProductsController#update` | Admin | Implemented | Memperbarui produk. Jika `stock_on_hand` dikirim, wajib sertakan `expected_stock_on_hand` (stok fisik saat form dibuka). Jika nilainya berbeda dari stok terkini, tidak ada perubahan dan API mengembalikan HTTP 409 `STOCK_UPDATE_CONFLICT`. Perubahan stok yang benar-benar terjadi wajib menyertakan `stock_change_reason`; alasan yang sudah di-trim disimpan di movement. `reserved_stock` tidak dapat diubah dari endpoint ini. |
| POST | `/admin/products/:id/images` | `Admin::ProductsController#upload_image` | Admin | Implemented | Mengunggah gambar melalui multipart file dan metadata gambar. |
| DELETE | `/admin/products/:id/images/:image_id` | `Admin::ProductsController#delete_image` | Admin | Implemented | Menghapus gambar produk. |
| GET | `/admin/payment-settings` | `Admin::PaymentsController#settings` | Admin | Implemented | Mengembalikan `bank_name`, `bank_account_name`, `bank_account_number`, dan `bank_transfer_instructions`. |
| PATCH | `/admin/payment-settings` | `Admin::PaymentsController#update_settings` | Admin | Implemented | Memperbarui field pengaturan yang diizinkan dan mengembalikan settings. |
| GET | `/admin/vouchers` | `Admin::VouchersController#index` | Admin | Implemented | Daftar voucher aktif dan nonaktif tanpa daftar redemption. |
| POST | `/admin/vouchers` | `Admin::VouchersController#create` | Admin | Implemented | Membuat voucher melalui allowlist field; AuditLog dibuat atomik. |
| GET | `/admin/vouchers/:id` | `Admin::VouchersController#show` | Admin | Implemented | Detail voucher tanpa data redemption atau PII customer. |
| PATCH | `/admin/vouchers/:id` | `Admin::VouchersController#update` | Admin | Implemented | Memperbarui field allowlist; deaktivasi melalui `is_active: false`; AuditLog dibuat atomik. Tidak ada hard-delete. |
| GET | `/admin/reviews` | `Admin::ReviewsController#index` | Admin | Implemented (M10 Reviews) | Daftar review dengan pagination dan filter visibility/product; tidak mengembalikan data pelanggan. |
| PATCH | `/admin/reviews/:id` | `Admin::ReviewsController#update` | Admin | Implemented (M10 Reviews) | Hanya menerima `is_visible` dan alasan wajib; perubahan dan AuditLog atomik. Tidak ada hard-delete. |

#### Advanced inventory — riwayat movement admin

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/inventory-movements` | `Admin::InventoryMovementsController#index` | Admin | Implemented (M10 Advanced Inventory) | Riwayat read-only; query opsional `page` (default 1), `per_page` (default 20, maksimum 100), `product_id`, `movement_type`, `from`, dan `to`. Tipe harus salah satu dari tipe movement yang terdaftar. `product_id` harus merujuk produk yang ada. Filter tanggal harus diberikan berpasangan, memakai `YYYY-MM-DD` inklusif WITA dan batas maksimal 366 hari dari `ReportingPeriod`; query memakai interval UTC half-open. Urutan `created_at DESC, id DESC`. |

Response memakai envelope `{ success, data, message }`; `data` berisi `movements` dan metadata `pagination` (`page`, `per_page`, `total_count`, `total_pages`). Setiap movement hanya menyertakan `id`, ringkasan produk (`id`, `name`, `sku`), `movement_type`, `quantity`, `stock_before`, `stock_after`, `notes`, `reference`, aktor (`id`, `name`, atau `null`), dan `created_at` ISO 8601. Endpoint admin-only; tidak ada endpoint untuk membuat, mengubah, atau menghapus movement.

Parameter pagination/filter invalid atau rentang tanggal invalid menghasilkan HTTP 422 dengan error terstruktur. Perubahan stok lewat PATCH menggunakan HTTP 409 `STOCK_UPDATE_CONFLICT` untuk stale `expected_stock_on_hand` atau konflik update stok; input stok/alasan invalid menghasilkan HTTP 422 `VALIDATION_ERROR`. Contoh perubahan stok:

```json
{
  "stock_on_hand": 24,
  "expected_stock_on_hand": 20,
  "stock_change_reason": "Hasil hitung stok fisik"
}
```

### 2.11 Admin dashboard report

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/reports/dashboard` | `Admin::ReportsController#dashboard` | Admin | Implemented | Wajib menerima `from` dan `to` dalam format `YYYY-MM-DD`; keduanya inklusif dengan batas maksimum 366 hari. Mengembalikan jumlah order dibuat, payment terverifikasi, refund diproses, penerimaan bersih, ringkasan kuantitas/subtotal bruto produk terjual, serta snapshot stok fisik/reserved/tersedia. |

Periode dashboard memakai kalender `Asia/Makassar` dan query half-open `[awal from, awal hari setelah to)` yang dikonversi ke UTC. Parameter kosong/tanggal tidak valid/rentang terbalik/terlalu panjang menghasilkan HTTP 422 dengan kode error `REPORT_PERIOD_REQUIRED`, `REPORT_DATE_INVALID`, `REPORT_PERIOD_INVALID`, atau `REPORT_PERIOD_TOO_LONG`. Response berisi periode dan timezone. Nilai agregat yang kosong bernilai `0`.

### 2.12 Admin sales report

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/reports/sales` | `Admin::ReportsController#sales` | Admin | Implemented | Sales Report JSON. Wajib `from` dan `to` (`YYYY-MM-DD`); `group_by=day|month` opsional dengan default `day`. Mengembalikan `period`, `group_by`, `totals`, dan `series`; validasi periode dan `group_by` yang tidak valid menghasilkan HTTP 422. |

### 2.13 Admin order report

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/reports/orders` | `Admin::ReportsController#orders` | Admin | Implemented | Laporan jumlah order berdasarkan `created_at` dan distribusi status order terkini. Wajib `from` dan `to` (`YYYY-MM-DD`); `group_by=day|month` opsional dengan default `day`. |

Order Report menggunakan periode kalender WITA inklusif maksimal 366 hari dan batas query UTC half-open seperti laporan lain. Parameter tanggal atau grouping tidak valid menghasilkan HTTP 422 dengan kode error laporan yang sesuai. Response berisi `period`, `group_by`, `totals`, dan `series`; `totals` memuat `total_orders` serta `by_status`, dan setiap bucket memuat `period`, `total_orders`, serta lima status (`awaiting_payment`, `processing`, `shipped`, `completed`, `cancelled`). Semua bucket kalender ditampilkan kronologis, termasuk bucket kosong dengan nilai numerik nol. Status adalah keadaan order saat laporan dibuat, bukan histori status pada tanggal bucket. Order dihitung tanpa memfilter status payment.

### 2.14 Admin product report

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/reports/products` | `Admin::ReportsController#products` | Admin | Implemented | Laporan kuantitas dan gross subtotal per produk dengan payment terverifikasi. Menerima `from` dan `to` wajib, `page` default 1, serta `per_page` default 20 dan maksimum 100. |

Periode memakai kalender WITA inklusif maksimal 366 hari dengan batas query UTC half-open. Hanya payment berstatus `paid` atau `refunded` berdasarkan `payments.verified_at` yang dihitung; `rejected` dikecualikan. Produk dikelompokkan berdasarkan `product_id`, termasuk produk nonaktif yang memiliki penjualan terverifikasi; produk tanpa penjualan pada periode tidak ditampilkan. Nama dan SKU menggunakan identitas katalog saat ini, sedangkan kuantitas dan `gross_amount` berasal dari `order_items.quantity` dan `order_items.subtotal`. Gross product sales tidak mencakup ongkir.

Response memuat `period`, `totals`, `products`, dan `pagination`. `totals` berisi `total_quantity`, `gross_product_amount`, `processed_refund_amount`, dan `total_products_sold` untuk seluruh periode, tidak hanya halaman aktif; `total_products_sold` adalah jumlah `product_id` unik yang memiliki penjualan terverifikasi. Setiap item `products` memiliki `product_id`, `name`, `sku`, `quantity`, dan `gross_amount`. Refund `processed` dihitung terpisah berdasarkan `refunds.processed_at`; refund `pending`/`rejected` tidak dihitung, tidak dialokasikan ke produk, dan tidak mengurangi gross. Urutan produk adalah gross menurun lalu `product_id` menaik. `page` harus berupa bilangan bulat minimal 1; `per_page` bilangan bulat 1–100. Pagination invalid menghasilkan HTTP 422 dengan kode `REPORT_PAGINATION_INVALID`.

### 2.15 Admin report CSV export

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/reports/:report.csv` | `Admin::ReportsController#export` | Admin | Implemented | Unduhan CSV untuk allowlist `sales`, `orders`, dan `products`; dashboard, inventory, serta payments tidak dapat diekspor melalui endpoint ini. |

Wajib `from` dan `to` format `YYYY-MM-DD`; validasi periode mengikuti `ReportingPeriod` (kalender WITA inklusif, maksimal 366 hari, interval UTC half-open). `group_by=day|month` berlaku untuk sales dan orders dengan default `day`; untuk products parameter `group_by` ditolak. Report di luar allowlist, parameter periode invalid, dan grouping invalid menghasilkan HTTP 422 dalam error envelope API. Ekspor dibatasi 10.000 baris data sebelum file dibuat; produk mencakup seluruh hasil periode, bukan hanya halaman Product Report JSON. Jika batas dilewati, respons HTTP 422 menggunakan kode `export_limit_exceeded` tanpa mengirim lampiran sebagian.

File menggunakan MIME `text/csv; charset=utf-8`, UTF-8 dengan BOM, `Content-Disposition: attachment`, dan nama deterministik: `sales-day|month-<from>-to-<to>.csv`, `orders-day|month-<from>-to-<to>.csv`, atau `products-<from>-to-<to>.csv`. Kolom tetap: sales (`bucket`, enam metrik Sales Report), orders (`period`, `total_orders`, dan lima status terkini), products (`product_id`, `name`, `sku`, `quantity`, `gross_amount`). Angka Rupiah dan kuantitas berupa integer tanpa pemformatan lokal. Isi mengikuti filter dan agregasi report JSON; produk memakai identitas katalog saat ini serta quantity/subtotal snapshot order item. Refund ditampilkan hanya pada metrik refund sales; refund tidak dialokasikan ke produk dan tidak mengurangi gross.

Ekspor tidak memuat PII, alamat, bukti pembayaran, token, atau referensi transfer. Nilai teks berbahaya dinetralkan sebelum serialisasi, lalu CSV writer standar melakukan quoting koma, kutip, dan newline.

### 2.16 Admin inventory report

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/reports/inventory` | `Admin::ReportsController#inventory` | Admin | Implemented | Snapshot stok saat ini dan pergerakan stok fisik per produk. Menerima `from` dan `to` wajib, `page` default 1, serta `per_page` default 20 dan maksimum 100. |

Periode memakai kalender WITA inklusif maksimal 366 hari dan interval query UTC half-open melalui `ReportingPeriod`. Produk aktif maupun nonaktif disertakan jika stok fisik/reserved saat ini lebih dari nol atau memiliki pergerakan fisik pada periode. Produk dengan stok/reserved nol dan tanpa pergerakan pada periode tidak disertakan. Snapshot `stock_on_hand`, `reserved_stock`, dan `available_stock` menunjukkan keadaan saat endpoint dipanggil, bukan keadaan historis pada akhir tanggal `to`.

Hanya `inventory_movements` bertipe `stock_in` dan `stock_out` dengan `created_at` dalam periode yang dihitung. `stock_in_quantity` dan `stock_out_quantity` disajikan sebagai kuantitas positif; reservation, reservation release, conversion, adjustment, dan tipe lain tidak termasuk pergerakan fisik laporan ini. Response berisi `period`, `totals`, `products`, dan `pagination`. `totals` berisi jumlah produk yang memenuhi kriteria, total snapshot stok fisik/reserved/tersedia, serta kuantitas stock-in/out untuk seluruh hasil, bukan hanya halaman aktif. Setiap produk menyertakan `product_id`, `name`, `sku`, `is_active`, `stock_on_hand`, `reserved_stock`, `available_stock`, `stock_in_quantity`, dan `stock_out_quantity`. Pagination invalid menghasilkan HTTP 422 dengan kode `REPORT_PAGINATION_INVALID`; validasi periode mengikuti kode dan format bersama laporan.

### 2.17 Admin analytics comparison

| Method | Path | Controller/action | Akses | Status | Fungsi dan kontrak penting |
|---|---|---|---|---|---|
| GET | `/admin/reports/analytics` | `Admin::ReportsController#analytics` | Admin | Backend CLOSED — PASS WITH NOTES (M10 Advanced Analytics) | Membandingkan totals report Sales, Orders, dan Products pada periode pilihan dengan periode kalender tepat sebelumnya yang berdurasi sama. |

Parameter `from` dan `to` wajib `YYYY-MM-DD`; `group_by` opsional, default `day`, menerima `day` atau `month`. Periode pilihan dan pembanding memakai `ReportingPeriod`, kalender WITA, batas maksimum 366 hari untuk masing-masing rentang, dan interval query UTC half-open. Periode pembanding tidak di-clamp terhadap tanggal transaksi pertama. Error parameter mengikuti report API: HTTP 422 dengan kode `REPORT_PERIOD_REQUIRED`, `REPORT_DATE_INVALID`, `REPORT_PERIOD_INVALID`, `REPORT_PERIOD_TOO_LONG`, atau `REPORT_GROUP_BY_INVALID`.

Response sukses menggunakan envelope `{ success, data, message }`. `data.periods` berisi `current` dan `previous` (`from`, `to`, `timezone`), disusul `group_by`, `metrics`, dan `series`. `metrics.sales` membandingkan enam totals Sales Report; `metrics.orders` membandingkan `total_orders` dan setiap status terkini; `metrics.products` membandingkan totals Product Report. Setiap metrik memuat `current`, `previous`, `delta` (`current - previous`), dan `percentage_delta`. Persentase dihitung sebagai `delta / previous * 100`, dibulatkan maksimal enam angka desimal hanya jika `previous > 0`; selain itu JSON `null`. Nilai uang dan delta absolut tidak dibulatkan.

`series.sales` dan `series.orders` menyajikan array M9 terpisah untuk `current` dan `previous`; tidak ada delta per bucket. Tidak ada perbandingan baris per produk atau snapshot inventory. Definisi M9 tetap berlaku: payment `paid`/`refunded` berdasarkan `verified_at`, refund `processed` berdasarkan `processed_at`, penerimaan bersih = pembayaran terverifikasi dikurangi refund diproses, nilai payment mencakup ongkir, dan refund tidak dialokasikan ke produk. Order status merupakan status terkini pada cohort tanggal pembuatan, bukan histori transisi. Response hanya agregat dan tidak memuat PII.

Implementasi memanggil Sales, Orders, dan Products report service untuk kedua periode (sekitar 34 operasi query report pada jalur penuh; jumlah aktual dapat dipengaruhi query cache). Query bersifat read-only dan tidak dibungkus dalam transaksi karena transaksi standar SQLite adapter proyek memulai `BEGIN IMMEDIATE` dan akan mengambil writer lock. Karena itu, endpoint belum menjamin seluruh agregat membaca satu snapshot database jika transaksi lain berubah di tengah request. Ini adalah keterbatasan konsistensi yang diketahui; tidak ada migration, index, retry umum, atau background job yang ditambahkan.

## 3. Business Rules

### Authentication and profile

- API menggunakan JWT Bearer Token melalui `Authorization: Bearer <token>`; token tidak diterima dari role yang dikirim client sebagai sumber otorisasi.
- Backend memvalidasi token, status user, role, dan ownership sesuai endpoint; role yang dikirim client tidak memberi hak akses.
- JWT frontend saat ini disimpan di `localStorage`, yang dapat dibaca JavaScript pada origin yang sama. Ini merupakan risiko pencurian token jika terjadi XSS, bukan proteksi XSS.
- Profile memakai `/auth/me` untuk membaca dan `/auth/profile` untuk memperbarui nama saja.

### Cart, checkout, and transaction snapshots

- Validasi user serta kepemilikan cart dan alamat.
- Semua operasi cart menggunakan cart milik user yang terautentikasi. Checkout mencari cart berdasarkan user tersebut dan alamat melalui alamat milik user yang sama.
- Checkout memvalidasi metode pengiriman aktif, produk/kategori aktif, kuantitas, dan stok; operasi pembentukan order/reservation bersifat transaksional.
- Checkout menyimpan snapshot item dan alamat penerima. Pengubahan alamat/katalog setelah checkout tidak mengganti snapshot order historis.
- Diskon checkout dihitung backend. Jika voucher tidak digunakan, `discount_amount` bernilai `0` dan `voucher_code` bernilai `null`; jika digunakan, keduanya berasal dari snapshot order.

### Payments, cancellation, and refunds

- Pembayaran adalah transfer bank manual. Bukti transfer perlu diperiksa admin; upload tidak berarti dana sudah diterima.
- Refund dilakukan melalui transfer manual di luar aplikasi dan hanya dikelola admin. Customer tidak dapat membuat refund atau membaca detail refund melalui API MVP.
- Refund dapat sebagian atau penuh dan hanya dapat dibuat untuk payment berstatus `paid`. Akumulasi refund `pending` + `processed` tidak boleh melebihi jumlah payment yang telah diterima; refund `rejected` tidak mengurangi batas dan pengajuan ulang memakai record baru.
- Status refund adalah `pending`, `processed`, atau `rejected`. Refund hanya menjadi `processed` setelah admin mengonfirmasi dana telah dikembalikan dan mencatat `reference_number`. Kegagalan transfer membiarkan refund `pending` sampai diselesaikan atau ditolak dengan catatan.
- Payment tetap `paid` selama refund belum penuh dan berubah menjadi `refunded` hanya ketika total refund `processed` mencapai jumlah payment. Refund tidak mengubah status order atau stok. Pembuatan, pemrosesan, dan penolakan dicatat dalam AuditLog.
- Endpoint admin refund yang tersedia tercantum pada tabel Payments and payment proof di atas; tidak ada endpoint refund customer.
- Cancellation eligibility memakai payment states `pending`, `rejected`, `waiting_verification` serta syarat order/deadline yang dijelaskan di atas.

### Shipping

- Metode yang ditampilkan melalui API adalah metode aktif. Pengelolaan shipment dilakukan admin secara manual melalui transisi yang tersedia.
- Admin dapat membuat, melihat, dan memperbarui shipping method melalui endpoint admin di atas. Penghapusan fisik tidak tersedia; metode dinonaktifkan melalui `is_active: false`. Nama metode yang sudah digunakan order/shipment tidak dapat diubah agar histori shipment tidak berubah. Checkout tetap hanya menerima metode aktif, sedangkan `orders.shipping_cost` menyimpan biaya transaksi saat checkout.
- Tidak ada API courier tracking atau integrasi courier.

## 4. Planned, Partial, and Deferred

Bagian ini bukan daftar endpoint yang tersedia. Endpoint yang dicantumkan sebagai **Planned** bukan route yang sudah terdaftar. Path tersebut tidak membuat klaim bahwa implementasi, request detail tambahan, atau response schema sudah tersedia.

| Fitur | Status | Yang dapat dipastikan dari source saat ini |
|---|---|---|
| Password reset | Planned (M4 — Authentication and authorization) | Belum ada route/action reset password. Path dan alur email tidak ditetapkan dalam dokumen ini. |
| Voucher | Implemented (M10-03A/M10-03B) | Admin CRUD, customer preview, validasi checkout otoritatif, reservasi kuota, snapshot transaksi, serta lifecycle redemption tersedia; preview tidak menahan kuota. |
| Wishlist | Implemented (M10) | GET, POST, DELETE customer tersedia; ownership menggunakan current user, duplikasi idempotent, dan item inactive tetap dapat dihapus. |
| Notifications | Backend Implemented (M10); UI Planned | Tiga route customer dan tujuh event bisnis tersedia di backend; halaman/inbox frontend belum tersedia. |
| Inventory administration | Implemented (M10 Advanced Inventory) | PATCH produk mendukung alasan perubahan stok dan perlindungan stale write melalui `expected_stock_on_hand`; riwayat tersedia read-only di `GET /admin/inventory-movements` dengan filter/pagination. `reserved_stock` tetap tidak dapat diubah melalui parameter produk. Reservation movements tetap merekam lifecycle internal checkout/pembayaran. Perilaku form stok dan halaman riwayat stok memiliki pengujian frontend otomatis. |
| Dashboard and reports | Implemented (M9 backend; M10 UI selesai dengan catatan) | Dashboard, Sales, Orders, Products, Inventory, Basic CSV Export, dan `/admin/reports/analytics` tersedia di backend. Advanced Analytics backend CLOSED — PASS WITH NOTES; UI dashboard, halaman analitik laporan, dan integrasi ekspor CSV (Sales, Orders, Products) telah Implemented di frontend. Payments Report tetap Deferred. |

#### Advanced Analytics and report UI — Backend CLOSED — PASS WITH NOTES; UI Implemented (M10)

Perbandingan backend tersedia melalui `GET /admin/reports/analytics`; kontrak endpoint dan response aktual dijelaskan pada Bagian 2.17. Periode mengikuti `ReportingPeriod` dan memakai periode kalender tepat sebelumnya dengan jumlah hari sama. Metrik, sumber timestamp, dan definisi tetap mengikuti layanan M9. UI admin (`AdminReportsPage`) untuk analitik perbandingan telah Implemented.

UI admin (`AdminDashboardPage` dan `AdminReportsPage`) telah Implemented mengonsumsi endpoint M9 dan endpoint analytics yang tersedia serta menghubungkan akses ekspor CSV yang ada. Advanced export UI hanya mencakup CSV Sales, Orders, dan Products dengan allowlist serta batas 10.000 baris yang berlaku. Tidak ada endpoint export baru, XLSX/PDF, async/background export, atau export Payments/Inventory. Backend analytics tetap admin-only, dan Payments Report tetap Deferred.

#### Notifications API — Implemented; UI Planned (M10)

Endpoint berikut tersedia pada backend. Halaman/inbox frontend masih Planned. Semua akses hanya untuk customer terautentikasi; query dan perubahan selalu dibatasi ke `current_user.notifications`. Admin tidak memiliki inbox global atau akses ke notifikasi customer.

| Method | Path | Akses | Status dan perilaku |
|---|---|---|---|
| GET | `/customer/notifications?page=&per_page=&status=` | Customer | Implemented; daftar notifikasi milik customer dan `unread_count` untuk seluruh notifikasi miliknya. `page` default 1, `per_page` default 20 dan maksimum 100. `status` menerima `all` (default), `read`, atau `unread`. Urutan `created_at DESC, id DESC`. |
| PATCH | `/customer/notifications/:id/read` | Customer pemilik notification | Implemented; menandai satu notification sebagai read dengan HTTP 200. Tidak menerima body atau timestamp dari client; request berulang tidak mengubah waktu read pertama. ID asing/tidak ditemukan menghasilkan 404 yang sama. |
| PATCH | `/customer/notifications/read-all` | Customer | Implemented; menandai semua notification unread milik current user sebagai read dengan HTTP 200; request berulang aman dan tidak memengaruhi pengguna lain. |

Response sukses memakai envelope `{ success, data, message }`. GET mengembalikan HTTP 200. Item daftar berisi `id`, `type`, `title`, `message`, `data`, `read_at`, dan `created_at`; tidak memuat `user_id` atau `event_key`. `data` hanya berisi `{ "order_id": <id> }` untuk navigasi ke order sendiri. `unread_count` tidak dipengaruhi filter atau halaman yang sedang ditampilkan. Daftar juga berisi pagination (`page`, `per_page`, `total_count`, `total_pages`). Nilai pagination atau `status` invalid menghasilkan 422. Tanpa token menghasilkan 401; token role non-customer menghasilkan 403. Customer tidak dapat mengubah status menjadi unread atau menghapus notification. Mark-one mengembalikan `data.notification`; mark-all mengembalikan `data.updated_count` dan `data.unread_count` (nol setelah sukses). Error memakai envelope standar `{ success: false, error: { code, message, details } }`.

Allowlist `type` dan sumber event/payload:

| Type | Sumber transisi | Data navigasi |
|---|---|---|
| `order_created` | Checkout berhasil commit | `order_id` |
| `payment_approved` | PaymentVerificationEvent approval | `order_id` |
| `payment_rejected` | PaymentVerificationEvent rejection saat payment menjadi `rejected` | `order_id` |
| `payment_expired` | Payment menjadi `expired`; termasuk rejection terlambat. Jika order ikut dibatalkan, pesan yang sama menjelaskan keduanya. | `order_id` |
| `order_cancelled` | CancellationRequest disetujui di luar transisi expiry | `order_id` |
| `order_shipped` | Shipment berubah menjadi shipped | `order_id` |
| `order_completed` | Order berubah menjadi completed | `order_id` |

Rejection yang membuat payment expired hanya menghasilkan `payment_expired`, bukan notifikasi rejection kedua. Semua type menavigasi melalui order milik penerima. Data/message diturunkan server-side, tidak menerima recipient/type/title/message/data/read_at dari client, dan tidak mengandung token, rekening, bukti transfer, atau PII yang tidak diperlukan.

Pembuatan event dilakukan dalam transaksi database yang sama dengan transisi bisnis. Insert notification yang gagal menyebabkan transaksi bisnis rollback. Deduplikasi memakai `event_key` stabil dan unique `(user_id, event_key)`, bukan nilai JSON `data`; key tidak dikirim ke response API. Notifikasi tidak dikirim ke email, WhatsApp, SMS, atau push. Transaksi dan constraint database mencegah event ganda untuk identitas yang sama; tidak ada klaim exactly-once di luar batas tersebut.

#### Kontrak API dan status Voucher M10

Admin CRUD dan customer preview berikut diimplementasikan pada M10-03A. Integrasi voucher pada checkout dan lifecycle redemption diimplementasikan pada M10-03B.

| Method | Path / payload | Akses | Status dan perilaku |
|---|---|---|---|
| GET | `/admin/vouchers` | Admin | Implemented; daftar voucher termasuk yang nonaktif. |
| POST | `/admin/vouchers` | Admin | Implemented; membuat voucher dengan validasi server-side dan AuditLog atomik. |
| GET | `/admin/vouchers/:id` | Admin | Implemented; membaca satu voucher. |
| PATCH | `/admin/vouchers/:id` | Admin | Implemented; memperbarui field yang diizinkan, menonaktifkan melalui `is_active: false`, dan mencatat AuditLog; tidak ada hard-delete. |
| POST | `/customer/vouchers/validate` | Customer terautentikasi | Implemented sebagai preview cart sendiri. Tidak mereservasi kuota atau menjamin voucher masih tersedia saat checkout. |
| POST | `/checkout` dengan `voucher_code` opsional | Customer | Implemented (M10-03B); kode dinormalisasi, kelayakan dan kuota divalidasi otoritatif di transaksi checkout, dan redemption `reserved` dibuat atomik. |

Request admin dapat mengelola `code`, `description`, `discount_type`, `discount_value`, `minimum_purchase`, `maximum_discount`, `usage_limit`, `per_user_limit`, `starts_at`, `expires_at`, dan `is_active`; ID, status redemption, hasil perhitungan diskon, dan actor ditentukan server. API melakukan trim dan uppercase pada kode sebelum digunakan. Body sukses menggunakan envelope proyek `{ "success": true, "data": ..., "message": "..." }`; payload di dalam `data` adalah:

| Endpoint | HTTP | Payload `data` | Envelope `message` |
|---|---:|---|---|
| `GET /admin/vouchers` | 200 | `{ "vouchers": [voucher, ...] }` | Pesan daftar berhasil diambil. |
| `GET /admin/vouchers/:id` | 200 | `{ "voucher": voucher }` | Pesan detail berhasil diambil. |
| `POST /admin/vouchers` | 201 | `{ "voucher": voucher }` | `Voucher berhasil dibuat.` |
| `PATCH /admin/vouchers/:id` | 200 | `{ "voucher": voucher }` | `Voucher berhasil diperbarui.` |

Dengan demikian body lengkap memakai envelope proyek: `success: true`, `data` berisi payload pada tabel, dan `message` berada di tingkat teratas. Bentuk payload `{ "voucher": ... }` dan teks pesannya mengikuti kontrak di atas.

Objek `voucher` admin berisi tepat field CRUD yang aman: `id`, `code`, `description`, `discount_type`, `discount_value`, `minimum_purchase`, `maximum_discount`, `usage_limit`, `per_user_limit`, `starts_at`, `expires_at`, `is_active`, `created_at`, dan `updated_at`. Timestamp memakai ISO 8601. Response CRUD biasa tidak menyertakan data pribadi customer atau daftar redemption individual. Tidak ada DELETE; voucher yang sudah digunakan dinonaktifkan. Error admin mengikuti envelope `{ "success": false, "error": { "code": "...", "message": "...", "details": {} } }`: malformed request HTTP 400 `INVALID_REQUEST`, belum terautentikasi 401 `AUTHENTICATION_REQUIRED`, role selain admin 403 `FORBIDDEN`, voucher tidak ditemukan 404 `VOUCHER_NOT_FOUND`, dan input tidak valid 422 `VALIDATION_ERROR`.

Request validasi customer wajib JSON dengan satu field kode:

```json
{ "code": "HEMAT20" }
```

Backend melakukan trim dan uppercase sebelum lookup. Field `code` yang hilang atau kosong menghasilkan HTTP 400 `INVALID_REQUEST` dengan bentuk `{ "success": false, "valid": false, "error": { "code": "INVALID_REQUEST", "message": "Field code wajib diisi.", "details": {} } }`. Cart tanpa item menghasilkan HTTP 422 `CART_EMPTY` dengan bentuk `{ "success": false, "valid": false, "error": { "code": "CART_EMPTY", "message": "Tambahkan produk ke keranjang sebelum memvalidasi voucher.", "details": {} } }`. Sebelum menghitung subtotal atau diskon, preview memeriksa seluruh item dalam cart customer saat ini mengikuti aturan checkout: produk dan kategorinya harus aktif, quantity harus positif, dan quantity tidak boleh melebihi stok tersedia (`stock_on_hand - reserved_stock`). Jika ada item tidak layak, seluruh preview ditolak tanpa diskon parsial. Produk/kategori tidak aktif menghasilkan HTTP 422 `PRODUCT_UNAVAILABLE`; quantity tidak valid menghasilkan HTTP 422 `INVALID_QUANTITY`; stok tidak cukup menghasilkan HTTP 422 `STOCK_UNAVAILABLE`. Bentuk error tetap `{ "success": false, "valid": false, "error": { "code": "...", "message": "...", "details": {} } }`, selaras dengan kode dan pesan checkout. Validasi customer yang sukses memakai HTTP 200 dan bentuk response berikut:

```json
{
  "success": true,
  "data": {
    "valid": true,
    "voucher": {
      "code": "HEMAT10",
      "discount_type": "percentage",
      "discount_value": 10
    },
    "discount_amount": 5000
  },
  "message": "Voucher dapat digunakan."
}
```

Field sukses yang dijamin adalah `valid`, `voucher`, `discount_amount`, dan `message` (message berada pada envelope response proyek). Preview hanya membaca cart, katalog, stok, dan eligibility voucher; preview tidak mengubah cart, stok, `reserved_stock`, order, payment, redemption, inventory movement, atau idempotency state. Pemeriksaan stok preview bersifat informatif; checkout tetap memeriksa ulang secara otoritatif karena keadaan dapat berubah setelah preview.

`voucher` hanya memuat allowlist customer: `code`, `discount_type`, dan `discount_value`; jangan menyertakan ID internal, jumlah redemption, kuota pengguna lain, atau informasi internal. Semua kegagalan customer validation menyertakan `valid: false`. Kegagalan bisnis memakai HTTP 422 dan bentuk `{ "success": false, "valid": false, "error": { "code": "...", "message": "...", "details": {} } }`. Kode error bisnis: `VOUCHER_INVALID` (kode tidak dikenal/tidak valid), `VOUCHER_INACTIVE`, `VOUCHER_NOT_STARTED`, `VOUCHER_EXPIRED`, `VOUCHER_MINIMUM_NOT_MET`, `VOUCHER_USAGE_LIMIT_REACHED`, dan `VOUCHER_USER_LIMIT_REACHED`. Seluruhnya memakai 422 karena request valid tetapi voucher tidak memenuhi syarat bisnis; pesan tidak mengungkap redemption atau kuota pengguna lain. Validasi memerlukan customer terautentikasi (401 jika tidak ada autentikasi; 403 untuk role non-customer). Preview menghitung dari harga dan quantity item cart saat ini; minimum purchase memakai subtotal produk sebelum ongkir. Preview tidak mereservasi kuota dan checkout tetap menjadi validasi otoritatif.

Checkout menerima `voucher_code` opsional. Backend menormalisasi kode sebelum validasi dan sebelum membentuk fingerprint idempotency; tanpa voucher, bentuk fingerprint lama dipertahankan, sementara kode nonblank ternormalisasi dimasukkan sebagai input fingerprint. Ketiadaan, null, string kosong, dan whitespace bermakna tanpa voucher; nilai eksplisit non-string menghasilkan HTTP 400 `INVALID_REQUEST`. Payload dengan kode sama setelah normalisasi memiliki fingerprint sama. Backend memvalidasi ulang seluruh aturan voucher dan kuota dalam transaksi checkout, lalu menghitung total di server. Jika kuota yang tersedia saat preview telah habis saat checkout, response adalah HTTP 422 `VOUCHER_USAGE_LIMIT_REACHED`; seluruh kegagalan voucher menggunakan kode `VOUCHER_*` yang sama seperti validasi customer, tetapi envelope checkout tetap envelope error checkout proyek tanpa field `valid`. Preview hanya memberi estimasi; checkout tetap otoritatif. Response order sukses menggunakan snapshot tersimpan (`voucher_code_snapshot`, `discount_amount`) dan API menamai field response sebagai `voucher_code`; client tidak boleh mengirim voucher ID, diskon, subtotal, ongkir, atau total. Retry dengan Idempotency-Key dan payload ternormalisasi sama mengembalikan response checkout tersimpan; kode voucher berbeda menghasilkan fingerprint berbeda dan conflict sesuai kontrak idempotency checkout.

Kegagalan voucher membatalkan transaksi checkout secara keseluruhan: order, payment, inventory reservation/movement, voucher redemption, pengosongan cart, serta idempotency record/response yang belum berhasil commit. Tidak boleh ada response sukses untuk transaksi yang rollback. Checkout tidak mengembalikan detail redemption customer lain.

Kontrak validasi/perhitungan voucher: jenis `fixed` atau `percentage`, nilai diskon positif, persentase maksimal 100; minimum pembelian memakai subtotal produk sebelum diskon dan tidak termasuk ongkir; diskon persentase dibulatkan ke bawah ke rupiah bulat; diskon fixed tidak boleh melebihi subtotal produk. `maximum_discount` hanya membatasi persentase dan nilai nol berarti tanpa batas. Satu voucher per order berlaku untuk semua produk aktif yang memenuhi syarat; targeting produk/kategori tidak tersedia. Limit global/per-user nol berarti tidak terbatas. Kuota menghitung redemption `reserved` + `used`, mengecualikan `released`; `starts_at` inklusif, `expires_at` eksklusif, dan batas null tidak membatasi.

Integrasi voucher checkout berstatus **Implemented (M10-03B)**. Payment proof deadline lifecycle backend juga berstatus **Implemented (M10-02A)**: bukti tepat waktu mempertahankan reservasi selama menunggu pemeriksaan dan dapat disetujui setelah tenggat jika state payment/order masih memenuhi syarat. Rejection sebelum tenggat hanya mengizinkan upload ulang sampai tenggat awal. Rejection setelah tenggat mengubah proof menjadi `rejected`, payment menjadi `expired`, order menjadi `cancelled`, dan melepas reservasi stok serta redemption `reserved` bila ada. Event verifikasi dan AuditLog berada dalam transaksi yang sama; kegagalan pencatatannya membatalkan perubahan database. Bukti yang belum diperiksa tidak otomatis ditolak atau kedaluwarsa, dan payment `paid` tidak kembali menjadi `rejected` atau `expired`. Approval, rejection, expiry, dan cancellation memeriksa state terkini dalam transaksi yang diserialisasi oleh adapter SQLite.

Risiko lifecycle yang masih terbuka: file bukti ditulis ke filesystem sebelum record database sehingga rollback dapat meninggalkan file privat yatim. Lock SQLite yang melewati busy timeout 5 detik dapat menggagalkan request/job; belum ada retry generik. Pengujian interleaving belum mencakup seluruh kemungkinan lock failure atau memeriksa jumlah AuditLog pada setiap interleaving.

Approval, rejection, expiry, dan cancellation bersamaan harus menghasilkan satu transisi pemenang berdasarkan state terbaru yang diperiksa dalam transaksi. Pada SQLite satu-writer, implementasi wajib memakai strategi serialisasi yang didukung versi Rails/adapter proyek dan melindungi pembacaan state sebelum transisi; jangan mengandalkan row-level lock PostgreSQL atau menganggap `.lock` cukup. Busy/locked transaction boleh dicoba ulang secara terbatas hanya dengan transaksi yang aman diulang dan tanpa menggandakan efek samping. Uji interleaving approval-vs-expiry, approval-vs-rejection, rejection-vs-expiry, dan cancellation-vs-approval; pastikan reservation tidak pernah dikonversi/dilepas dua kali. Jangan melakukan efek eksternal yang tidak dapat diulang di dalam siklus retry.

`auth_sessions` ditunda sesuai keputusan proyek; pencabutan JWT memakai `jwt_revocations`. Ini tidak menambah endpoint session.

### Additional report status

Dashboard, Sales Report, Order Report, Product Report, Inventory Report, dan Basic CSV Export yang tersedia dijelaskan pada Bagian 2.11–2.16. Belum ada endpoint laporan tambahan yang dijadwalkan sebagai deliverable M9.

#### Payments Report — Deferred

Payments Report terpisah bukan bagian dari deliverable M9 saat ini. Endpoint `/admin/reports/payments` belum tersedia dan belum dijadwalkan untuk milestone berikutnya. Cakupan masa depan tetap terbuka berdasarkan kebutuhan produk.

#### Sales Report JSON contract

Sales Report memakai `from` dan `to` wajib dengan format ketat `YYYY-MM-DD`, periode inklusif maksimal 366 hari kalender WITA, dan `group_by` opsional (`day` default atau `month`). Tanggal kosong/invalid, rentang terbalik, dan rentang terlalu panjang menggunakan HTTP 422 serta kode periode yang sama dengan dashboard. Nilai `group_by` selain `day`/`month` menghasilkan HTTP 422 dalam envelope error API dengan kode `REPORT_GROUP_BY_INVALID`. Endpoint hanya dapat diakses admin.

Response sukses menggunakan envelope JSON API dan berisi:
- `period`: `from`, `to`, dan `timezone` (`Asia/Makassar`).
- `group_by`: granularity yang dipakai.
- `totals`: `orders_count`, `products_quantity`, `product_gross_amount`, `verified_payment_amount`, `processed_refund_amount`, dan `net_receipts_amount` untuk keseluruhan periode.
- `series`: daftar bucket kronologis dengan keenam metrik yang sama. Key bucket harian berformat `YYYY-MM-DD`; bulanan `YYYY-MM`. Semua bucket kalender yang beririsan dengan rentang disertakan dengan nilai nol bila tidak ada aktivitas; tidak ada bucket kalender di luar rentang.

Timestamp setiap metrik mengikuti sumber masing-masing: order memakai `orders.created_at`; payment dan produk memakai `payments.verified_at`; refund memakai `refunds.processed_at`. Payment `paid`/`refunded` dihitung dan `rejected` dikecualikan meskipun memiliki `verified_at`. Refund `processed` dikurangkan, sedangkan `pending`/`rejected` tidak. `product_gross_amount` berasal dari subtotal item tanpa ongkir; `verified_payment_amount` mencakup ongkir; refund tidak dialokasikan ke produk atau ongkir. `net_receipts_amount` = `verified_payment_amount - processed_refund_amount`. Total dihitung secara independen berdasarkan timestamp sumber tiap metrik, bukan dijumlahkan dari asumsi bahwa semua metrik memiliki tanggal kejadian yang sama.

CSV bukan bagian dari M9-04. Basic CSV Export tersedia pada M9-07 untuk Sales, Orders, dan Products; ekspor Dashboard, Inventory, dan Payments tidak tersedia melalui endpoint ini. Integrasi UI ekspor CSV (Sales, Orders, Products) telah Implemented pada M10 tanpa menambah format atau endpoint export baru.

Timezone bisnis laporan adalah `Asia/Makassar` (WITA, UTC+08:00); konfigurasi Rails dan batas filter dashboard mengikuti timezone ini sementara timestamp database tetap UTC. Dashboard saat ini mensyaratkan rentang khusus melalui `from` dan `to`. Preset periode cepat hari ini, 7 hari, dan 30 hari kalender belum tersedia pada endpoint lain yang masih direncanakan. Rentang khusus inklusif, maksimal 366 hari kalender; filter memakai interval `[awal hari from, awal hari setelah to)` WITA yang dikonversi ke timestamp penyimpanan UTC. Refund dipartisi berdasarkan `processed_at` dan dapat membuat penerimaan bersih suatu periode negatif.

Penerimaan bruto menggunakan payment yang pernah berhasil diverifikasi dan berstatus `paid` atau `refunded`, berdasarkan `verified_at`; `verified_at` tanpa pemeriksaan status tidak cukup karena payment rejected juga dapat memiliki timestamp tersebut. Refund yang mengurangi penerimaan hanya berstatus `processed`, berdasarkan `processed_at`; pending/rejected dikecualikan. **Penerimaan Bersih** = total payment terverifikasi - total refund `processed`. Nilai payment mencakup subtotal, diskon, dan ongkir. Refund tidak dialokasikan ke produk atau ongkir. Produk memakai kuantitas/subtotal bruto item dari order dengan payment terverifikasi, refund terpisah; laporan order menggunakan `created_at` dan status terkini. Inventory membedakan `stock_on_hand`, `reserved_stock`, stok tersedia (`stock_on_hand - reserved_stock`), dan pergerakan fisik `stock_in`/`stock_out`; reservation/release bukan pergerakan fisik. Snapshot hanya menunjukkan keadaan saat laporan diminta.

CSV memakai nilai rupiah integer, timestamp ISO 8601 dengan zona waktu bila timestamp menjadi kolom, quoting standar, BOM UTF-8, dan netralisasi formula injection. Ekspor tidak memuat nama/email/telepon/alamat pelanggan, bukti pembayaran, token, atau referensi transfer. Kontrak Basic CSV Export yang tersedia dijelaskan pada Bagian 2.15.

## 5. Implementation Notes

Endpoint lain yang disebut dalam PRD, DATABASE, atau rencana pengembangan tidak otomatis menjadi endpoint API. Status **Implemented** hanya berlaku pada daftar di Bagian 2. Perubahan routes/controller harus diikuti pembaruan daftar endpoint dan test yang sesuai.
