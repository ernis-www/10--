CREATE DATABASE IF NOT EXISTS forma_store
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;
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
  status ENUM('pending', 'approved', 'rejected', 'suspended') NOT NULL DEFAULT 'pending',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_seller_profiles_user (user_id),
  KEY idx_seller_profiles_status_created (status, created_at),
  CONSTRAINT fk_seller_profiles_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO seller_profiles (id, user_id, shop_name, phone, description, status)
VALUES
  (1, NULL, 'Ала-Тоо Маркет', '+996 700 000 000', 'Демонстрационная витрина.', 'approved'),
  (2, NULL, 'Техно плюс', '+996 700 000 001', 'Демонстрационная витрина электроники.', 'approved'),
  (3, NULL, 'Стиль рядом', '+996 700 000 002', 'Демонстрационная витрина одежды и аксессуаров.', 'approved')
ON DUPLICATE KEY UPDATE shop_name = VALUES(shop_name);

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

CREATE TABLE IF NOT EXISTS products (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  seller_id BIGINT UNSIGNED NOT NULL,
  name VARCHAR(180) NOT NULL,
  category VARCHAR(80) NOT NULL,
  price DECIMAL(10, 2) NOT NULL,
  old_price DECIMAL(10, 2) DEFAULT NULL,
  image VARCHAR(1000) NOT NULL,
  badge VARCHAR(80) DEFAULT NULL,
  description TEXT NOT NULL,
  stock INT UNSIGNED NOT NULL DEFAULT 0,
  is_active TINYINT(1) NOT NULL DEFAULT 1,
  sort_order INT NOT NULL DEFAULT 0,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  INDEX idx_products_catalog (is_active, sort_order, id),
  INDEX idx_products_seller (seller_id, is_active, created_at),
  CONSTRAINT fk_products_seller FOREIGN KEY (seller_id) REFERENCES seller_profiles (id) ON DELETE RESTRICT,
  CONSTRAINT chk_products_price CHECK (price >= 0),
  CONSTRAINT chk_products_old_price CHECK (old_price IS NULL OR old_price >= price)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS orders (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  order_number VARCHAR(20) NOT NULL,
  seller_id BIGINT UNSIGNED NOT NULL,
  customer_name VARCHAR(100) NOT NULL,
  phone VARCHAR(30) NOT NULL,
  address VARCHAR(500) NOT NULL,
  comment VARCHAR(1000) DEFAULT NULL,
  total DECIMAL(12, 2) NOT NULL,
  currency CHAR(3) NOT NULL DEFAULT 'KGS',
  commission_bps INT UNSIGNED NOT NULL DEFAULT 1000,
  platform_commission DECIMAL(12, 2) NOT NULL DEFAULT 0,
  seller_net DECIMAL(12, 2) NOT NULL DEFAULT 0,
  payment_status ENUM('not_configured', 'pending', 'paid', 'failed', 'refunded') NOT NULL DEFAULT 'not_configured',
  status ENUM('new', 'processing', 'shipped', 'completed', 'cancelled') NOT NULL DEFAULT 'new',
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_orders_order_number (order_number),
  INDEX idx_orders_seller_status_created (seller_id, status, created_at),
  CONSTRAINT fk_orders_seller FOREIGN KEY (seller_id) REFERENCES seller_profiles (id) ON DELETE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS order_items (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  order_id BIGINT UNSIGNED NOT NULL,
  product_id BIGINT UNSIGNED DEFAULT NULL,
  product_name VARCHAR(180) NOT NULL,
  unit_price DECIMAL(10, 2) NOT NULL,
  quantity INT UNSIGNED NOT NULL,
  PRIMARY KEY (id),
  INDEX idx_order_items_order (order_id),
  CONSTRAINT fk_order_items_order FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
  CONSTRAINT fk_order_items_product FOREIGN KEY (product_id) REFERENCES products (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT INTO products (seller_id, name, category, price, old_price, image, badge, description, stock, sort_order)
SELECT 2, 'Наушники беспроводные', 'Электроника', 7990, NULL, 'https://images.unsplash.com/photo-1505740420928-5e560c06d30e?auto=format&fit=crop&w=900&q=80', NULL, 'Беспроводные наушники для музыки и звонков.', 15, 1
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Наушники беспроводные');
INSERT INTO products (seller_id, name, category, price, image, badge, description, stock, sort_order)
SELECT 3, 'Кроссовки повседневные', 'Одежда и обувь', 6490, 'https://images.unsplash.com/photo-1542291026-7eec264c27ff?auto=format&fit=crop&w=900&q=80', NULL, 'Удобные кроссовки для города и прогулок.', 9, 2
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Кроссовки повседневные');
INSERT INTO products (seller_id, name, category, price, old_price, image, badge, description, stock, sort_order)
SELECT 1, 'Настольная лампа', 'Дом и интерьер', 5490, NULL, 'https://images.unsplash.com/photo-1507473885765-e6ed057f782c?auto=format&fit=crop&w=900&q=80', NULL, 'Лаконичная лампа с тёплым рассеянным светом.', 6, 3
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Настольная лампа');
INSERT INTO products (seller_id, name, category, price, image, description, stock, sort_order)
SELECT 3, 'Рюкзак городской', 'Сумки и аксессуары', 3690, 'https://images.unsplash.com/photo-1553062407-98eeb64c6a62?auto=format&fit=crop&w=900&q=80', 'Лёгкий городской рюкзак для повседневных вещей.', 11, 4
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Рюкзак городской');
INSERT INTO products (seller_id, name, category, price, image, badge, description, stock, sort_order)
SELECT 1, 'Набор для ухода за кожей', 'Красота и уход', 1890, 'https://images.unsplash.com/photo-1608248543803-ba4f8c70ae0b?auto=format&fit=crop&w=900&q=80', NULL, 'Базовый набор для ежедневного ухода.', 13, 5
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Набор для ухода за кожей');
INSERT INTO products (seller_id, name, category, price, image, description, stock, sort_order)
SELECT 2, 'Коврик для тренировок', 'Спорт', 2190, 'https://images.unsplash.com/photo-1599447421416-3414500d18a5?auto=format&fit=crop&w=900&q=80', 'Нескользящий коврик для занятий дома и в зале.', 8, 6
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Коврик для тренировок');
INSERT INTO products (seller_id, name, category, price, image, description, stock, sort_order)
SELECT 1, 'Книга в мягкой обложке', 'Книги и хобби', 890, 'https://images.unsplash.com/photo-1544947950-fa07a98d237f?auto=format&fit=crop&w=900&q=80', 'Книга для отдыха и вдохновения.', 20, 7
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Книга в мягкой обложке');
INSERT INTO products (seller_id, name, category, price, image, description, stock, sort_order)
SELECT 1, 'Керамическая ваза', 'Дом и интерьер', 2490, 'https://images.unsplash.com/photo-1578500494198-246f612d3b3d?auto=format&fit=crop&w=900&q=80', 'Керамическая ваза ручной работы в природном оттенке.', 12, 8
WHERE NOT EXISTS (SELECT 1 FROM products WHERE name = 'Керамическая ваза');
