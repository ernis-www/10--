<?php
declare(strict_types=1);

require __DIR__ . '/bootstrap.php';

if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    header('Allow: POST');
    respond(405, ['error' => 'Метод запроса не поддерживается.']);
}

require_same_origin();

session_name('forma_admin');
session_set_cookie_params([
    'httponly' => true,
    'secure' => !empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off',
    'samesite' => 'Strict',
    'path' => '/',
]);
session_start();

$data = json_body();
$action = $data['action'] ?? '';

if ($action === 'login') {
    $passwordHash = getenv('ADMIN_PASSWORD_HASH');
    if (!$passwordHash) {
        respond(503, ['error' => 'Вход администратора не настроен. Добавьте ADMIN_PASSWORD_HASH в переменные окружения сервера.']);
    }
    $password = $data['password'] ?? '';
    if (!is_string($password) || !password_verify($password, $passwordHash)) {
        respond(401, ['error' => 'Неверный пароль.']);
    }
    session_regenerate_id(true);
    $_SESSION['admin'] = true;
    $_SESSION['csrf'] = bin2hex(random_bytes(32));
    respond(200, ['csrf' => $_SESSION['csrf']]);
}

if (!isset($_SESSION['admin'])) {
    respond(401, ['error' => 'Сначала войдите в панель администратора.']);
}

if ($action === 'logout') {
    if (!hash_equals((string) ($_SESSION['csrf'] ?? ''), (string) ($data['csrf'] ?? ''))) {
        respond(403, ['error' => 'Сессия устарела. Обновите страницу.']);
    }
    $_SESSION = [];
    session_destroy();
    respond(200, ['ok' => true]);
}

if (!hash_equals((string) ($_SESSION['csrf'] ?? ''), (string) ($data['csrf'] ?? ''))) {
    respond(403, ['error' => 'Сессия устарела. Обновите страницу и войдите снова.']);
}

try {
    $pdo = database();

    if ($action === 'orders') {
        $orders = $pdo->query(
            'SELECT o.id, o.order_number, o.customer_name, o.phone, o.address, o.comment,
                    o.total, o.currency, o.payment_status, o.status, o.created_at, s.shop_name
             FROM orders o
             INNER JOIN seller_profiles s ON s.id = o.seller_id
             ORDER BY o.created_at DESC
             LIMIT 100'
        )->fetchAll();

        if ($orders) {
            $ids = array_map(static fn(array $order): int => (int) $order['id'], $orders);
            $placeholders = implode(',', array_fill(0, count($ids), '?'));
            $itemsStatement = $pdo->prepare(
                "SELECT order_id, product_name, unit_price, quantity
                 FROM order_items
                 WHERE order_id IN ($placeholders)
                 ORDER BY id ASC"
            );
            $itemsStatement->execute($ids);
            $itemsByOrder = [];
            foreach ($itemsStatement->fetchAll() as $item) {
                $itemsByOrder[(int) $item['order_id']][] = $item;
            }
            foreach ($orders as &$order) {
                $order['items'] = $itemsByOrder[(int) $order['id']] ?? [];
            }
            unset($order);
        }

        respond(200, ['orders' => $orders]);
    }

    if ($action === 'sellers') {
        $sellers = $pdo->query(
            'SELECT sp.id, sp.shop_name, sp.phone, sp.description, sp.status, sp.created_at, u.email
             FROM seller_profiles sp
             INNER JOIN users u ON u.id = sp.user_id
             ORDER BY (sp.status = \'pending\') DESC, sp.created_at DESC
             LIMIT 200'
        )->fetchAll();
        respond(200, ['sellers' => $sellers]);
    }

    if ($action === 'seller_status') {
        $sellerId = filter_var($data['seller_id'] ?? null, FILTER_VALIDATE_INT);
        $status = $data['status'] ?? '';
        if (!$sellerId || !in_array($status, ['approved', 'rejected', 'suspended'], true)) {
            respond(422, ['error' => 'Проверьте выбранного продавца и статус.']);
        }
        $allowedPrevious = [
            'approved' => ['pending', 'suspended'],
            'rejected' => ['pending'],
            'suspended' => ['approved'],
        ][$status];
        $previousPlaceholders = implode(',', array_fill(0, count($allowedPrevious), '?'));
        $updateSeller = $pdo->prepare(
            'UPDATE seller_profiles
             SET status = ?
             WHERE id = ? AND user_id IS NOT NULL AND status IN (' . $previousPlaceholders . ')'
        );
        $updateSeller->execute(array_merge([$status, $sellerId], $allowedPrevious));
        if ($updateSeller->rowCount() !== 1) {
            respond(409, ['error' => 'Продавец не найден или этот переход статуса недопустим.']);
        }
        respond(200, ['ok' => true]);
    }

    if ($action === 'status') {
        $orderId = filter_var($data['order_id'] ?? null, FILTER_VALIDATE_INT);
        $status = $data['status'] ?? '';
        $allowedStatuses = ['new', 'processing', 'shipped', 'completed', 'cancelled'];
        if (!$orderId || !in_array($status, $allowedStatuses, true)) {
            respond(422, ['error' => 'Проверьте выбранный заказ и его статус.']);
        }

        $pdo->beginTransaction();
        $orderStatement = $pdo->prepare('SELECT id, status FROM orders WHERE id = :id FOR UPDATE');
        $orderStatement->execute(['id' => $orderId]);
        $order = $orderStatement->fetch();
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
            respond(422, ['error' => 'Отправленный или выполненный заказ нельзя отменить через панель.']);
        }
        if ($order['status'] !== 'cancelled' && $status === 'cancelled') {
            $restoreStock = $pdo->prepare(
                'UPDATE products p
                 INNER JOIN order_items oi ON oi.product_id = p.id
                 SET p.stock = p.stock + oi.quantity
                 WHERE oi.order_id = :order_id'
            );
            $restoreStock->execute(['order_id' => $orderId]);
        }
        $update = $pdo->prepare('UPDATE orders SET status = :status WHERE id = :id');
        $update->execute(['status' => $status, 'id' => $orderId]);
        $pdo->commit();
        respond(200, ['ok' => true]);
    }

    respond(400, ['error' => 'Неизвестная команда панели администратора.']);
} catch (Throwable $error) {
    if (isset($pdo) && $pdo instanceof PDO && $pdo->inTransaction()) {
        $pdo->rollBack();
    }
    error_log('Kerben admin API: ' . $error->getMessage());
    respond(500, ['error' => 'Не удалось выполнить запрос. Попробуйте ещё раз.']);
}
