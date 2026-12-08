<?php
declare(strict_types=1);

require __DIR__ . '/bootstrap.php';

if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    header('Allow: POST');
    respond(405, ['error' => 'Метод запроса не поддерживается.']);
}

require_same_origin();

session_name('kerben_seller');
session_set_cookie_params([
    'httponly' => true,
    'secure' => !empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off',
    'samesite' => 'Strict',
    'path' => '/',
]);
session_start();

$isMultipart = str_starts_with($_SERVER['CONTENT_TYPE'] ?? '', 'multipart/form-data');
$data = $isMultipart ? $_POST : json_body();
$action = $data['action'] ?? '';

function seller_profile(PDO $pdo, int $sellerId): array
{
    $statement = $pdo->prepare(
        'SELECT sp.id, sp.shop_name, sp.phone, sp.description, sp.status, sp.created_at, u.email
         FROM seller_profiles sp
         LEFT JOIN users u ON u.id = sp.user_id
         WHERE sp.id = :id'
    );
    $statement->execute(['id' => $sellerId]);
    $profile = $statement->fetch();
    if (!$profile) {
        respond(401, ['error' => 'Профиль продавца не найден. Войдите снова.']);
    }
    return $profile;
}

function require_seller_csrf(array $data): int
{
    if (!isset($_SESSION['seller_id'])) {
        respond(401, ['error' => 'Сначала войдите в кабинет продавца.']);
    }
    if (!hash_equals((string) ($_SESSION['csrf'] ?? ''), (string) ($data['csrf'] ?? ''))) {
        respond(403, ['error' => 'Сессия устарела. Обновите страницу и войдите снова.']);
    }
    return (int) $_SESSION['seller_id'];
}

function save_uploaded_product_image(): string
{
    $file = $_FILES['image'] ?? null;
    if (!is_array($file) || ($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
        throw new RuntimeException('Выберите изображение товара.');
    }
    if (!is_uploaded_file($file['tmp_name']) || (int) $file['size'] > 5 * 1024 * 1024) {
        throw new RuntimeException('Изображение должно быть меньше 5 МБ.');
    }

    $finfo = new finfo(FILEINFO_MIME_TYPE);
    $mime = $finfo->file($file['tmp_name']);
    $extensions = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp'];
    if (!isset($extensions[$mime])) {
        throw new RuntimeException('Загрузите изображение в формате JPG, PNG или WebP.');
    }
    $dimensions = getimagesize($file['tmp_name']);
    if ($dimensions === false || $dimensions[0] > 6000 || $dimensions[1] > 6000) {
        throw new RuntimeException('Изображение не прошло проверку или его размер слишком большой.');
    }

    $directory = dirname(__DIR__) . DIRECTORY_SEPARATOR . 'uploads' . DIRECTORY_SEPARATOR . 'products';
    if (!is_dir($directory) && !mkdir($directory, 0755, true) && !is_dir($directory)) {
        throw new RuntimeException('Не удалось подготовить папку для изображений.');
    }
    $filename = bin2hex(random_bytes(16)) . '.' . $extensions[$mime];
    if (!move_uploaded_file($file['tmp_name'], $directory . DIRECTORY_SEPARATOR . $filename)) {
        throw new RuntimeException('Не удалось сохранить изображение товара.');
    }
    return 'uploads/products/' . $filename;
}

if ($action === 'register') {
    $email = strtolower(trim((string) ($data['email'] ?? '')));
    $password = $data['password'] ?? '';
    $shopName = trim((string) ($data['shop_name'] ?? ''));
    $phone = trim((string) ($data['phone'] ?? ''));
    $description = trim((string) ($data['description'] ?? ''));
    $normalizedPhone = preg_replace('/[\s().-]/u', '', $phone);

    if (($data['privacy_consent'] ?? null) !== 'on') {
        respond(422, ['error' => 'Подтвердите согласие на обработку данных продавца.']);
    }
    if (!filter_var($email, FILTER_VALIDATE_EMAIL) || strlen($email) > 190) {
        respond(422, ['error' => 'Введите корректный адрес электронной почты.']);
    }
    if (!is_string($password) || strlen($password) < 12 || strlen($password) > 72) {
        respond(422, ['error' => 'Пароль должен содержать от 12 до 72 байт.']);
    }
    if (!preg_match('/^.{2,120}$/us', $shopName)) {
        respond(422, ['error' => 'Название магазина должно содержать от 2 до 120 символов.']);
    }
    if (!is_string($normalizedPhone) || !preg_match('/^\+996\d{9}$/', $normalizedPhone)) {
        respond(422, ['error' => 'Укажите номер Кыргызстана в формате +996 700 123 456.']);
    }
    if (!preg_match('/^.{0,500}$/us', $description)) {
        respond(422, ['error' => 'Описание магазина слишком длинное.']);
    }

    try {
        $pdo = database();
        $pdo->beginTransaction();
        $createUser = $pdo->prepare(
            'INSERT INTO users (email, password_hash, role)
             VALUES (:email, :password_hash, :role)'
        );
        $createUser->execute([
            'email' => $email,
            'password_hash' => password_hash($password, PASSWORD_DEFAULT),
            'role' => 'seller',
        ]);
        $userId = (int) $pdo->lastInsertId();
        $createProfile = $pdo->prepare(
            'INSERT INTO seller_profiles (user_id, shop_name, phone, description, status)
             VALUES (:user_id, :shop_name, :phone, :description, :status)'
        );
        $createProfile->execute([
            'user_id' => $userId,
            'shop_name' => $shopName,
            'phone' => $phone,
            'description' => $description === '' ? null : $description,
            'status' => 'pending',
        ]);
        $sellerId = (int) $pdo->lastInsertId();
        $pdo->commit();
        session_regenerate_id(true);
        $_SESSION['seller_id'] = $sellerId;
        $_SESSION['csrf'] = bin2hex(random_bytes(32));
        respond(201, [
            'csrf' => $_SESSION['csrf'],
            'profile' => seller_profile($pdo, $sellerId),
        ]);
    } catch (PDOException $error) {
        if (isset($pdo) && $pdo instanceof PDO && $pdo->inTransaction()) {
            $pdo->rollBack();
        }
        if ($error->getCode() === '23000') {
            respond(409, ['error' => 'Пользователь с таким адресом уже зарегистрирован.']);
        }
        error_log('KERBEN seller registration: ' . $error->getMessage());
        respond(500, ['error' => 'Не удалось создать аккаунт. Попробуйте позже.']);
    } catch (Throwable $error) {
        if (isset($pdo) && $pdo instanceof PDO && $pdo->inTransaction()) {
            $pdo->rollBack();
        }
        error_log('KERBEN seller registration: ' . $error->getMessage());
        respond(500, ['error' => 'Не удалось создать аккаунт. Попробуйте позже.']);
    }
}

if ($action === 'login') {
    $email = strtolower(trim((string) ($data['email'] ?? '')));
    $password = $data['password'] ?? '';
    if (!filter_var($email, FILTER_VALIDATE_EMAIL) || !is_string($password)) {
        respond(422, ['error' => 'Проверьте адрес электронной почты и пароль.']);
    }
    try {
        $pdo = database();
        $statement = $pdo->prepare(
            'SELECT u.password_hash, sp.id AS seller_id
             FROM users u
             INNER JOIN seller_profiles sp ON sp.user_id = u.id
             WHERE u.email = :email AND u.role = :role'
        );
        $statement->execute(['email' => $email, 'role' => 'seller']);
        $user = $statement->fetch();
        if (!$user || !password_verify($password, $user['password_hash'])) {
            respond(401, ['error' => 'Неверный адрес электронной почты или пароль.']);
        }
        session_regenerate_id(true);
        $_SESSION['seller_id'] = (int) $user['seller_id'];
        $_SESSION['csrf'] = bin2hex(random_bytes(32));
        respond(200, [
            'csrf' => $_SESSION['csrf'],
            'profile' => seller_profile($pdo, (int) $user['seller_id']),
        ]);
    } catch (Throwable $error) {
        error_log('KERBEN seller login: ' . $error->getMessage());
        respond(500, ['error' => 'Не удалось выполнить вход. Попробуйте позже.']);
    }
}

if ($action === 'me') {
    if (!isset($_SESSION['seller_id'])) {
        respond(200, ['authenticated' => false]);
    }
    try {
        $pdo = database();
        respond(200, [
            'authenticated' => true,
            'csrf' => $_SESSION['csrf'],
            'profile' => seller_profile($pdo, (int) $_SESSION['seller_id']),
        ]);
    } catch (Throwable $error) {
        error_log('KERBEN seller session: ' . $error->getMessage());
        respond(500, ['error' => 'Не удалось загрузить профиль продавца.']);
    }
}

$sellerId = require_seller_csrf($data);

if ($action === 'logout') {
    $_SESSION = [];
    session_destroy();
    respond(200, ['ok' => true]);
}

try {
    $pdo = database();
    $profile = seller_profile($pdo, $sellerId);

    if ($action === 'products') {
        $statement = $pdo->prepare(
            'SELECT id, name, category, price, image, stock, is_active, created_at
             FROM products
             WHERE seller_id = :seller_id
             ORDER BY created_at DESC'
        );
        $statement->execute(['seller_id' => $sellerId]);
        respond(200, ['products' => $statement->fetchAll()]);
    }

    if ($action === 'save_product') {
        if ($profile['status'] !== 'approved') {
            respond(403, ['error' => 'Добавлять товары можно после одобрения аккаунта.']);
        }
        $name = trim((string) ($data['name'] ?? ''));
        $category = trim((string) ($data['category'] ?? ''));
        $description = trim((string) ($data['description'] ?? ''));
        $price = trim((string) ($data['price'] ?? ''));
        $stock = filter_var($data['stock'] ?? null, FILTER_VALIDATE_INT);

        if (!preg_match('/^.{2,180}$/us', $name)) {
            respond(422, ['error' => 'Название товара должно содержать от 2 до 180 символов.']);
        }
        if (!preg_match('/^.{2,80}$/us', $category)) {
            respond(422, ['error' => 'Укажите категорию длиной от 2 до 80 символов.']);
        }
        if (!preg_match('/^\d{1,8}(?:\.\d{1,2})?$/', $price) || (float) $price <= 0) {
            respond(422, ['error' => 'Укажите корректную цену в сомах.']);
        }
        if ($stock === false || $stock < 0 || $stock > 99999) {
            respond(422, ['error' => 'Количество должно быть от 0 до 99 999.']);
        }
        if (strlen($description) > 4000) {
            respond(422, ['error' => 'Описание товара слишком длинное.']);
        }

        $imagePath = save_uploaded_product_image();
        try {
            $insert = $pdo->prepare(
                'INSERT INTO products
                  (seller_id, name, category, price, image, description, stock, is_active)
                 VALUES
                  (:seller_id, :name, :category, :price, :image, :description, :stock, :is_active)'
            );
            $insert->execute([
                'seller_id' => $sellerId,
                'name' => $name,
                'category' => $category,
                'price' => number_format((float) $price, 2, '.', ''),
                'image' => $imagePath,
                'description' => $description,
                'stock' => $stock,
                'is_active' => 1,
            ]);
        } catch (Throwable $error) {
            $storedPath = dirname(__DIR__) . DIRECTORY_SEPARATOR . str_replace('/', DIRECTORY_SEPARATOR, $imagePath);
            if (is_file($storedPath)) {
                unlink($storedPath);
            }
            throw $error;
        }
        respond(201, ['ok' => true]);
    }

    if ($action === 'deactivate_product') {
        if ($profile['status'] !== 'approved') {
            respond(403, ['error' => 'Управление товарами недоступно для этого статуса магазина.']);
        }
        $productId = filter_var($data['product_id'] ?? null, FILTER_VALIDATE_INT);
        if (!$productId) {
            respond(422, ['error' => 'Выберите товар.']);
        }
        $update = $pdo->prepare(
            'UPDATE products SET is_active = 0
             WHERE id = :id AND seller_id = :seller_id'
        );
        $update->execute(['id' => $productId, 'seller_id' => $sellerId]);
        if ($update->rowCount() === 0) {
            respond(404, ['error' => 'Товар не найден или уже скрыт.']);
        }
        respond(200, ['ok' => true]);
    }

    if ($action === 'orders') {
        $orders = $pdo->prepare(
            'SELECT id, order_number, customer_name, phone, address, comment,
                    total, currency, payment_status, status, created_at
             FROM orders
             WHERE seller_id = :seller_id
             ORDER BY created_at DESC
             LIMIT 100'
        );
        $orders->execute(['seller_id' => $sellerId]);
        $rows = $orders->fetchAll();
        if ($rows) {
            $ids = array_map(static fn(array $order): int => (int) $order['id'], $rows);
            $placeholders = implode(',', array_fill(0, count($ids), '?'));
            $items = $pdo->prepare(
                "SELECT order_id, product_name, unit_price, quantity
                 FROM order_items WHERE order_id IN ($placeholders) ORDER BY id ASC"
            );
            $items->execute($ids);
            $grouped = [];
            foreach ($items->fetchAll() as $item) {
                $grouped[(int) $item['order_id']][] = $item;
            }
            foreach ($rows as &$order) {
                $order['items'] = $grouped[(int) $order['id']] ?? [];
            }
            unset($order);
        }
        respond(200, ['orders' => $rows]);
    }

    if ($action === 'order_status') {
        if ($profile['status'] !== 'approved') {
            respond(403, ['error' => 'Управление заказами временно недоступно для этого магазина.']);
        }
        $orderId = filter_var($data['order_id'] ?? null, FILTER_VALIDATE_INT);
        $status = $data['status'] ?? '';
        if (!$orderId || !in_array($status, ['processing', 'shipped', 'completed', 'cancelled'], true)) {
            respond(422, ['error' => 'Проверьте выбранный заказ и его статус.']);
        }
        $pdo->beginTransaction();
        $find = $pdo->prepare('SELECT id, status FROM orders WHERE id = :id AND seller_id = :seller_id FOR UPDATE');
        $find->execute(['id' => $orderId, 'seller_id' => $sellerId]);
        $order = $find->fetch();
        if (!$order) {
            $pdo->rollBack();
            respond(404, ['error' => 'Заказ не найден.']);
        }
        if ($order['status'] === 'cancelled' && $status !== 'cancelled') {
            $pdo->rollBack();
            respond(422, ['error' => 'Отменённый заказ нельзя вернуть в работу.']);
        }
        if ($status === 'cancelled' && in_array($order['status'], ['shipped', 'completed'], true)) {
            $pdo->rollBack();
            respond(422, ['error' => 'Отправленный или выполненный заказ нельзя отменить через кабинет.']);
        }
        if ($order['status'] !== 'cancelled' && $status === 'cancelled') {
            $restore = $pdo->prepare(
                'UPDATE products p
                 INNER JOIN order_items oi ON oi.product_id = p.id
                 SET p.stock = p.stock + oi.quantity
                 WHERE oi.order_id = :order_id AND p.seller_id = :seller_id'
            );
            $restore->execute(['order_id' => $orderId, 'seller_id' => $sellerId]);
        }
        $update = $pdo->prepare('UPDATE orders SET status = :status WHERE id = :id AND seller_id = :seller_id');
        $update->execute(['status' => $status, 'id' => $orderId, 'seller_id' => $sellerId]);
        $pdo->commit();
        respond(200, ['ok' => true]);
    }

    respond(400, ['error' => 'Неизвестная команда кабинета продавца.']);
} catch (Throwable $error) {
    if (isset($pdo) && $pdo instanceof PDO && $pdo->inTransaction()) {
        $pdo->rollBack();
    }
    error_log('KERBEN seller API: ' . $error->getMessage());
    respond(500, ['error' => 'Не удалось выполнить запрос. Попробуйте ещё раз.']);
}
