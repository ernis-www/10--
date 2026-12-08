<?php
declare(strict_types=1);

require __DIR__ . '/bootstrap.php';

if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    header('Allow: POST');
    respond(405, ['error' => 'Метод запроса не поддерживается.']);
}

require_same_origin();

$data = json_body();
$name = trim((string) ($data['customer_name'] ?? ''));
$phone = trim((string) ($data['phone'] ?? ''));
$address = trim((string) ($data['address'] ?? ''));
$comment = trim((string) ($data['comment'] ?? ''));
$items = $data['items'] ?? null;

if (($data['privacy_consent'] ?? null) !== 'on') {
    respond(422, ['error' => 'Подтвердите согласие на обработку данных для заказа.']);
}
if (!preg_match('/^.{2,100}$/us', $name)) {
    respond(422, ['error' => 'Укажите имя длиной от 2 до 100 символов.']);
}
$normalizedPhone = preg_replace('/[\s().-]/u', '', $phone);
if (!is_string($normalizedPhone) || !preg_match('/^\+996\d{9}$/', $normalizedPhone)) {
    respond(422, ['error' => 'Укажите номер Кыргызстана в формате +996 700 123 456.']);
}
if (!preg_match('/^.{5,500}$/us', $address)) {
    respond(422, ['error' => 'Укажите адрес доставки длиной от 5 до 500 символов.']);
}
if (strlen($comment) > 4000) {
    respond(422, ['error' => 'Комментарий слишком длинный.']);
}
if (!is_array($items) || count($items) < 1 || count($items) > 30) {
    respond(422, ['error' => 'Корзина пуста или содержит слишком много товаров.']);
}

$quantities = [];
foreach ($items as $item) {
    if (!is_array($item)) {
        respond(422, ['error' => 'Проверьте состав корзины.']);
    }
    $productId = filter_var($item['product_id'] ?? null, FILTER_VALIDATE_INT);
    $quantity = filter_var($item['quantity'] ?? null, FILTER_VALIDATE_INT);
    if (!$productId || !$quantity || $quantity < 1 || $quantity > 99) {
        respond(422, ['error' => 'Проверьте количество товаров в корзине.']);
    }
    $quantities[$productId] = ($quantities[$productId] ?? 0) + $quantity;
    if ($quantities[$productId] > 99) {
        respond(422, ['error' => 'Превышено допустимое количество товара.']);
    }
}

$pdo = null;
try {
    $pdo = database();
    $pdo->beginTransaction();

    $placeholders = implode(',', array_fill(0, count($quantities), '?'));
    $statement = $pdo->prepare(
        "SELECT p.id, p.seller_id, p.name, p.price, p.stock
         FROM products p
         INNER JOIN seller_profiles s ON s.id = p.seller_id
         WHERE p.is_active = 1 AND s.status = 'approved' AND p.id IN ($placeholders)
         FOR UPDATE"
    );
    $statement->execute(array_keys($quantities));
    $products = $statement->fetchAll();
    if (count($products) !== count($quantities)) {
        $pdo->rollBack();
        respond(422, ['error' => 'Некоторые товары больше недоступны. Обновите страницу и проверьте корзину.']);
    }
    $sellerIds = array_unique(array_map(static fn(array $product): int => (int) $product['seller_id'], $products));
    if (count($sellerIds) !== 1) {
        $pdo->rollBack();
        respond(422, ['error' => 'В одном заказе можно оформить товары только одного продавца.']);
    }
    $sellerId = (int) reset($sellerIds);

    $totalCents = 0;
    foreach ($products as $product) {
        $quantity = $quantities[(int) $product['id']];
        if ($quantity > (int) $product['stock']) {
            $pdo->rollBack();
            respond(422, ['error' => 'Товара «' . $product['name'] . '» осталось меньше, чем в вашей корзине.']);
        }
        $totalCents += (int) round((float) $product['price'] * 100) * $quantity;
    }

    $settings = $pdo->query(
        'SELECT commission_bps, currency, payment_enabled
         FROM marketplace_settings
         WHERE id = 1'
    )->fetch();
    if (!$settings) {
        throw new RuntimeException('Marketplace payment settings are missing.');
    }
    if ((int) $settings['payment_enabled'] !== 0) {
        $pdo->rollBack();
        respond(503, ['error' => 'Онлайн-оплата ещё не подключена. Временно нельзя включить её только настройкой базы данных.']);
    }
    $commissionBps = (int) $settings['commission_bps'];
    $commissionCents = intdiv($totalCents * $commissionBps + 5000, 10000);
    $orderNumber = 'K' . date('ymd') . strtoupper(bin2hex(random_bytes(3)));
    $insertOrder = $pdo->prepare(
        'INSERT INTO orders (
           order_number, seller_id, customer_name, phone, address, comment, total,
           currency, commission_bps, platform_commission, seller_net, payment_status, status
         )
         VALUES (
           :order_number, :seller_id, :customer_name, :phone, :address, :comment, :total,
           :currency, :commission_bps, :platform_commission, :seller_net, :payment_status, :status
         )'
    );
    $insertOrder->execute([
        'order_number' => $orderNumber,
        'seller_id' => $sellerId,
        'customer_name' => $name,
        'phone' => $phone,
        'address' => $address,
        'comment' => $comment === '' ? null : $comment,
        'total' => sprintf('%d.%02d', intdiv($totalCents, 100), $totalCents % 100),
        'currency' => $settings['currency'],
        'commission_bps' => $commissionBps,
        'platform_commission' => sprintf('%d.%02d', intdiv($commissionCents, 100), $commissionCents % 100),
        'seller_net' => sprintf('%d.%02d', intdiv($totalCents - $commissionCents, 100), ($totalCents - $commissionCents) % 100),
        'payment_status' => 'not_configured',
        'status' => 'new',
    ]);
    $orderId = (int) $pdo->lastInsertId();

    $insertItem = $pdo->prepare(
        'INSERT INTO order_items (order_id, product_id, product_name, unit_price, quantity)
         VALUES (:order_id, :product_id, :product_name, :unit_price, :quantity)'
    );
    $updateStock = $pdo->prepare('UPDATE products SET stock = stock - :quantity WHERE id = :id');
    foreach ($products as $product) {
        $productId = (int) $product['id'];
        $quantity = $quantities[$productId];
        $insertItem->execute([
            'order_id' => $orderId,
            'product_id' => $productId,
            'product_name' => $product['name'],
            'unit_price' => $product['price'],
            'quantity' => $quantity,
        ]);
        $updateStock->execute(['quantity' => $quantity, 'id' => $productId]);
    }

    $pdo->commit();
    respond(201, ['order_number' => $orderNumber]);
} catch (Throwable $error) {
    if ($pdo instanceof PDO && $pdo->inTransaction()) {
        $pdo->rollBack();
    }
    error_log('Kerben order API: ' . $error->getMessage());
    respond(500, ['error' => 'Не удалось сохранить заказ. Пожалуйста, попробуйте ещё раз или свяжитесь с магазином.']);
}
