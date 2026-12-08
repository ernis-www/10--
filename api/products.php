<?php
declare(strict_types=1);

require __DIR__ . '/bootstrap.php';

if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'GET') {
    header('Allow: GET');
    respond(405, ['error' => 'Метод запроса не поддерживается.']);
}

try {
    $statement = database()->query(
        'SELECT p.id, p.seller_id, s.shop_name AS seller_name,
                p.name, p.category, p.price, p.old_price, p.image,
                p.badge, p.description, p.stock
         FROM products p
         INNER JOIN seller_profiles s ON s.id = p.seller_id
         WHERE p.is_active = 1 AND s.status = \'approved\'
         ORDER BY p.sort_order ASC, p.id DESC'
    );
    respond(200, ['products' => $statement->fetchAll()]);
} catch (Throwable $error) {
    error_log('Kerben products API: ' . $error->getMessage());
    respond(500, ['error' => 'Не удалось загрузить каталог. Проверьте подключение к базе данных.']);
}
