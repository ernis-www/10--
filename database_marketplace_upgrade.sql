USE forma_store;

CREATE TABLE IF NOT EXISTS users (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  email VARCHAR(190) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  role ENUM('seller') NOT NULL DEFAULT 'seller',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_users_email (email)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS seller_profiles (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  user_id BIGINT UNSIGNED DEFAULT NULL,
  shop_name VARCHAR(120) NOT NULL,
  phone VARCHAR(30) NOT NULL,
  description VARCHAR(500) DEFAULT NULL,
  status ENUM('pending', 'approved', 'rejected') NOT NULL DEFAULT 'pending',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_seller_profiles_user (user_id),
  KEY idx_seller_profiles_status_created (status, created_at),
  CONSTRAINT fk_seller_profiles_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE seller_profiles
  MODIFY COLUMN status ENUM('pending', 'approved', 'rejected', 'suspended') NOT NULL DEFAULT 'pending';

INSERT INTO seller_profiles (id, user_id, shop_name, phone, description, status)
VALUES (1, NULL, 'Демонстрационная витрина', '+996 700 000 000', 'Примеры товаров. Замените их на товары реальных продавцов.', 'approved')
ON DUPLICATE KEY UPDATE shop_name = VALUES(shop_name);
INSERT INTO seller_profiles (id, user_id, shop_name, phone, description, status)
VALUES
  (2, NULL, 'Техно плюс', '+996 700 000 001', 'Демонстрационная витрина электроники.', 'approved'),
  (3, NULL, 'Стиль рядом', '+996 700 000 002', 'Демонстрационная витрина одежды и аксессуаров.', 'approved')
ON DUPLICATE KEY UPDATE shop_name = VALUES(shop_name);

ALTER TABLE products
  ADD COLUMN seller_id BIGINT UNSIGNED NULL AFTER id;
UPDATE products SET seller_id = 1 WHERE seller_id IS NULL;
ALTER TABLE products
  MODIFY COLUMN seller_id BIGINT UNSIGNED NOT NULL,
  ADD INDEX idx_products_seller (seller_id, is_active, created_at),
  ADD CONSTRAINT fk_products_seller FOREIGN KEY (seller_id) REFERENCES seller_profiles (id) ON DELETE RESTRICT;

ALTER TABLE orders
  ADD COLUMN seller_id BIGINT UNSIGNED NULL AFTER order_number,
  ADD COLUMN currency CHAR(3) NOT NULL DEFAULT 'KGS',
  ADD COLUMN commission_bps INT UNSIGNED NOT NULL DEFAULT 1000,
  ADD COLUMN platform_commission DECIMAL(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN seller_net DECIMAL(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN payment_status ENUM('not_configured', 'pending', 'paid', 'failed', 'refunded') NOT NULL DEFAULT 'not_configured';
UPDATE orders SET seller_id = 1 WHERE seller_id IS NULL;
ALTER TABLE orders
  MODIFY COLUMN seller_id BIGINT UNSIGNED NOT NULL,
  ADD INDEX idx_orders_seller_status_created (seller_id, status, created_at),
  ADD CONSTRAINT fk_orders_seller FOREIGN KEY (seller_id) REFERENCES seller_profiles (id) ON DELETE RESTRICT;

CREATE TABLE IF NOT EXISTS marketplace_settings (
  id TINYINT UNSIGNED NOT NULL DEFAULT 1,
  commission_bps INT UNSIGNED NOT NULL DEFAULT 1000,
  currency CHAR(3) NOT NULL DEFAULT 'KGS',
  payout_delay_days TINYINT UNSIGNED NOT NULL DEFAULT 7,
  payment_enabled TINYINT(1) NOT NULL DEFAULT 0,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  CONSTRAINT chk_marketplace_settings_singleton CHECK (id = 1),
  CONSTRAINT chk_marketplace_commission CHECK (commission_bps <= 10000)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO marketplace_settings (id) VALUES (1)
ON DUPLICATE KEY UPDATE id = VALUES(id);
