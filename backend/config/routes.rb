Rails.application.routes.draw do
  get "/health", to: "health_check#index"

  scope :auth, module: :auth do
    post "/register", action: :register
    post "/login", action: :login
    delete "/logout", action: :logout
    get "/me", action: :me
    patch "/profile", action: :update_profile
    get "/admin", action: :admin_only
    get "/customer", action: :customer_only
  end

  get "/categories", to: "categories#index"
  get "/categories/:slug", to: "categories#show"
  get "/products", to: "products#index"
  get "/products/:slug", to: "products#show"
  get "/products/:slug/reviews", to: "product_reviews#index"
  get "/products/:slug/images/:image_id", to: "products#image"
  get "/shipping-methods", to: "shipping_methods#index"

  get "/cart", to: "cart#index"
  post "/cart/items", to: "cart#create_item"
  patch "/cart/items/:id", to: "cart#update_item"
  delete "/cart/items/:id", to: "cart#destroy_item"
  delete "/cart/items", to: "cart#clear"
  get "/customer/addresses", to: "addresses#index"
  post "/customer/addresses", to: "addresses#create"
  patch "/customer/addresses/:id", to: "addresses#update"
  delete "/customer/addresses/:id", to: "addresses#destroy"
  get "/customer/wishlist", to: "customer/wishlists#show"
  post "/customer/wishlist/items", to: "customer/wishlists#create_item"
  delete "/customer/wishlist/items/:id", to: "customer/wishlists#destroy_item"
  get "/customer/reviews/eligible", to: "customer/reviews#eligible"
  get "/customer/reviews", to: "customer/reviews#index"
  post "/customer/order-items/:order_item_id/review", to: "customer/reviews#create"
  patch "/customer/reviews/:id", to: "customer/reviews#update"
  get "/customer/notifications", to: "customer/notifications#index"
  patch "/customer/notifications/read-all", to: "customer/notifications#mark_all_read"
  patch "/customer/notifications/:id/read", to: "customer/notifications#mark_read"
  post "/checkout", to: "checkout#create"
  get "/customer/orders", to: "orders#index"
  get "/customer/orders/:id", to: "orders#show"
  post "/customer/vouchers/validate", to: "customer/vouchers#validate"
  get "/customer/orders/:order_id/cancellation-requests", to: "cancellation_requests#index"
  post "/customer/orders/:order_id/cancellation-requests", to: "cancellation_requests#create"
  post "/customer/orders/:order_id/payment-proof", to: "payments#upload_proof"
  get "/customer/orders/:order_id/payment-proofs/:proof_id", to: "payments#proof"

  namespace :admin do
    get "/reports/:report.csv", to: "reports#export"
    get "/reports/dashboard", to: "reports#dashboard"
    get "/reports/analytics", to: "reports#analytics"
    get "/reports/sales", to: "reports#sales"
    get "/reports/orders", to: "reports#orders"
    get "/reports/products", to: "reports#products"
    get "/reports/inventory", to: "reports#inventory"
    get "/inventory-movements", to: "inventory_movements#index"
    get "/orders", to: "orders#index"
    get "/orders/:id", to: "orders#show"
    post "/orders/:order_id/shipments", to: "shipments#create"
    patch "/shipments/:id/pack", to: "shipments#pack"
    patch "/shipments/:id/ship", to: "shipments#ship"
    patch "/shipments/:id/deliver", to: "shipments#deliver"
    get "/cancellation-requests", to: "cancellation_requests#index"
    post "/cancellation-requests/:id/approve", to: "cancellation_requests#approve"
    post "/cancellation-requests/:id/reject", to: "cancellation_requests#reject"
    get "/payments", to: "payments#index"
    get "/payments/:id", to: "payments#show"
    get "/payments/:id/proofs/:proof_id", to: "payments#proof"
    post "/payments/:id/approve", to: "payments#approve"
    post "/payments/:id/reject", to: "payments#reject"
    get "/refunds", to: "refunds#index"
    get "/refunds/:id", to: "refunds#show"
    post "/payments/:payment_id/refunds", to: "refunds#create"
    post "/refunds/:id/process", to: "refunds#mark_processed"
    post "/refunds/:id/reject", to: "refunds#reject"
    get "/payment-settings", to: "payments#settings"
    patch "/payment-settings", to: "payments#update_settings"
    get "/shipping-methods", to: "shipping_methods#index"
    post "/shipping-methods", to: "shipping_methods#create"
    patch "/shipping-methods/:id", to: "shipping_methods#update"
    get "/categories", to: "categories#index"
    post "/categories", to: "categories#create"
    patch "/categories/:id", to: "categories#update"
    get "/vouchers", to: "vouchers#index"
    post "/vouchers", to: "vouchers#create"
    get "/vouchers/:id", to: "vouchers#show"
    patch "/vouchers/:id", to: "vouchers#update"
    get "/reviews", to: "reviews#index"
    patch "/reviews/:id", to: "reviews#update"
    get "/products", to: "products#index"
    post "/products", to: "products#create"
    patch "/products/:id", to: "products#update"
    post "/products/:id/images", to: "products#upload_image"
    delete "/products/:id/images/:image_id", to: "products#delete_image"
  end

  get "up" => "rails/health#show", as: :rails_health_check

  match "*unmatched", to: "errors#not_found", via: :all
end
