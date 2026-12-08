const demoProducts = [
  { id: 1, seller_id: 2, seller_name: "Техно плюс", name: "Наушники беспроводные", category: "Электроника", price: 7990, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1505740420928-5e560c06d30e?auto=format&fit=crop&w=900&q=80", description: "Беспроводные наушники для музыки и звонков.", stock: 15 },
  { id: 2, seller_id: 3, seller_name: "Стиль рядом", name: "Кроссовки повседневные", category: "Одежда и обувь", price: 6490, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1542291026-7eec264c27ff?auto=format&fit=crop&w=900&q=80", description: "Удобные кроссовки для города и прогулок.", stock: 9 },
  { id: 3, seller_id: 1, seller_name: "Ала-Тоо Маркет", name: "Настольная лампа", category: "Дом и интерьер", price: 5490, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1507473885765-e6ed057f782c?auto=format&fit=crop&w=900&q=80", description: "Лаконичная лампа с тёплым рассеянным светом.", stock: 6 },
  { id: 4, seller_id: 3, seller_name: "Стиль рядом", name: "Рюкзак городской", category: "Сумки и аксессуары", price: 3690, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1553062407-98eeb64c6a62?auto=format&fit=crop&w=900&q=80", description: "Лёгкий городской рюкзак для повседневных вещей.", stock: 11 },
  { id: 5, seller_id: 1, seller_name: "Ала-Тоо Маркет", name: "Набор для ухода за кожей", category: "Красота и уход", price: 1890, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1608248543803-ba4f8c70ae0b?auto=format&fit=crop&w=900&q=80", description: "Базовый набор для ежедневного ухода.", stock: 13 },
  { id: 6, seller_id: 2, seller_name: "Техно плюс", name: "Коврик для тренировок", category: "Спорт", price: 2190, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1599447421416-3414500d18a5?auto=format&fit=crop&w=900&q=80", description: "Нескользящий коврик для занятий дома и в зале.", stock: 8 },
  { id: 7, seller_id: 1, seller_name: "Ала-Тоо Маркет", name: "Книга в мягкой обложке", category: "Книги и хобби", price: 890, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1544947950-fa07a98d237f?auto=format&fit=crop&w=900&q=80", description: "Книга для отдыха и вдохновения.", stock: 20 },
  { id: 8, seller_id: 1, seller_name: "Ала-Тоо Маркет", name: "Керамическая ваза", category: "Дом и интерьер", price: 2490, old_price: null, badge: null, image: "https://images.unsplash.com/photo-1578500494198-246f612d3b3d?auto=format&fit=crop&w=900&q=80", description: "Керамическая ваза ручной работы в природном оттенке.", stock: 12 }
];

const productTranslationKeys = [
  { name: "demo.headphones", category: "demo.electronics", seller: "demo.techStore", description: "demo.headphonesDesc" },
  { name: "demo.shoes", category: "demo.clothes", seller: "demo.styleStore", description: "demo.shoesDesc" },
  { name: "demo.lamp", category: "demo.home", seller: "demo.alaStore", description: "demo.lampDesc" },
  { name: "demo.backpack", category: "demo.accessories", seller: "demo.styleStore", description: "demo.backpackDesc" },
  { name: "demo.skincare", category: "demo.beauty", seller: "demo.alaStore", description: "demo.skincareDesc" },
  { name: "demo.mat", category: "demo.sport", seller: "demo.techStore", description: "demo.matDesc" },
  { name: "demo.book", category: "demo.books", seller: "demo.alaStore", description: "demo.bookDesc" },
  { name: "demo.vase", category: "demo.home", seller: "demo.alaStore", description: "demo.vaseDesc" }
];
const i18n = window.kerbenI18n;
const productGrid = document.querySelector("#product-grid");
const categoryFilters = document.querySelector("#category-filters");
let usingDemoProducts = false;
function restoreCart() {
  try {
    const saved = JSON.parse(localStorage.getItem("forma-cart") || "[]");
    if (!Array.isArray(saved)) throw new Error("Сохранённая корзина имеет неверный формат.");
    return saved
      .filter((entry) => Array.isArray(entry) && Number.isSafeInteger(Number(entry[0])) && Number(entry[0]) > 0 && Number.isInteger(Number(entry[1])) && Number(entry[1]) > 0)
      .map(([id, quantity]) => [Number(id), Number(quantity)]);
  } catch (error) {
    console.error("Не удалось восстановить корзину:", error);
    return [];
  }
}
const cart = new Map(restoreCart());
let products = [];
let activeCategory = null;
let toastTimer;

const escapeHtml = (value) => String(value).replace(/[&<>"']/g, (character) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[character]);

function getDemoProducts() {
  return demoProducts.map((product, index) => {
    const keys = productTranslationKeys[index];
    return {
      ...product,
      name: i18n.t(keys.name),
      category: i18n.t(keys.category),
      seller_name: i18n.t(keys.seller),
      description: i18n.t(keys.description)
    };
  });
}

async function loadProducts() {
  try {
    const response = await fetch("api/products.php", { headers: { Accept: "application/json" } });
    if (!response.ok) throw new Error("Сервер каталога ответил ошибкой.");
    const data = await response.json();
    if (!Array.isArray(data.products)) throw new Error("Сервер вернул некорректный каталог.");
    products = data.products;
    usingDemoProducts = false;
  } catch (error) {
    products = getDemoProducts();
    usingDemoProducts = true;
    const notice = document.querySelector("#catalog-notice");
    notice.hidden = false;
    notice.textContent = i18n.t("catalog.demo");
    console.error("Не удалось загрузить каталог из базы данных:", error);
  }
  for (const [id, quantity] of cart) {
    const product = products.find((item) => Number(item.id) === id);
    if (!product || Number(product.stock) < 1) cart.delete(id);
    else if (quantity > Number(product.stock)) cart.set(id, Number(product.stock));
  }
  renderFilters();
  renderProducts();
  renderCart();
}

function renderFilters() {
  const categories = [...new Set(products.map((product) => product.category))];
  if (activeCategory && !categories.includes(activeCategory)) activeCategory = null;
  categoryFilters.innerHTML = `
    <button class="filter-button${activeCategory === null ? " active" : ""}" type="button" data-category-all="true" aria-pressed="${activeCategory === null}">${escapeHtml(i18n.t("catalog.all"))}</button>
    ${categories.map((category) =>
      `<button class="filter-button${category === activeCategory ? " active" : ""}" type="button" data-category="${escapeHtml(category)}" aria-pressed="${category === activeCategory}">${escapeHtml(category)}</button>`
    ).join("")}
  `;
}

function filteredProducts() {
  const query = document.querySelector("#search-input").value.trim().toLocaleLowerCase(i18n.locale);
  const sort = document.querySelector("#sort-select").value;
  const matches = products.filter((product) =>
    (activeCategory === null || product.category === activeCategory) &&
    `${product.name} ${product.category} ${product.description || ""}`.toLocaleLowerCase(i18n.locale).includes(query)
  );
  if (sort === "price-asc") matches.sort((a, b) => Number(a.price) - Number(b.price));
  if (sort === "price-desc") matches.sort((a, b) => Number(b.price) - Number(a.price));
  return matches;
}

function renderProducts() {
  const matches = filteredProducts();
  document.querySelector("#empty-state").hidden = matches.length > 0;
  productGrid.innerHTML = matches.map((product) => `
    <article class="product-card">
      <div class="product-photo">
        <img src="${escapeHtml(product.image)}" alt="${escapeHtml(product.name)}" loading="lazy">
        ${product.badge ? `<span class="product-badge">${escapeHtml(product.badge)}</span>` : ""}
      </div>
      <div class="product-info">
        <div><p class="product-category">${escapeHtml(product.category)}</p><h3 class="product-name">${escapeHtml(product.name)}</h3><p class="product-seller">${escapeHtml(product.seller_name || i18n.t("common.seller"))}</p></div>
        <p class="product-price">${i18n.formatCurrency(Number(product.price))}${product.old_price ? `<del>${i18n.formatCurrency(Number(product.old_price))}</del>` : ""}</p>
      </div>
      <button class="add-button" type="button" data-add="${Number(product.id)}" ${Number(product.stock) < 1 ? "disabled" : ""}>
        ${Number(product.stock) < 1 ? escapeHtml(i18n.t("product.unavailable")) : escapeHtml(i18n.t("cart.addToCart"))} <span aria-hidden="true">+</span>
      </button>
    </article>
  `).join("");
}

function renderCart() {
  const cartItems = document.querySelector("#cart-items");
  let count = 0;
  let total = 0;
  const rows = [];
  let sellerName = "";
  for (const [id, quantity] of cart) {
    const product = products.find((item) => Number(item.id) === Number(id));
    if (!product) continue;
    count += quantity;
    total += Number(product.price) * quantity;
    sellerName = product.seller_name || i18n.t("common.seller");
    rows.push(`
      <div class="cart-item">
        <img src="${escapeHtml(product.image)}" alt="">
        <div class="cart-item-info">
          <b>${escapeHtml(product.name)}</b><small>${i18n.formatCurrency(Number(product.price))}</small>
          <div class="quantity-control">
            <button type="button" data-quantity="${Number(id)}" data-change="-1" aria-label="${escapeHtml(i18n.t("cart.decrease"))}">−</button>
            <span>${quantity}</span>
            <button type="button" data-quantity="${Number(id)}" data-change="1" aria-label="${escapeHtml(i18n.t("cart.increase"))}">+</button>
          </div>
        </div>
        <div class="cart-item-end"><span>${i18n.formatCurrency(Number(product.price) * quantity)}</span><button class="remove-item" type="button" data-remove="${Number(id)}">${escapeHtml(i18n.t("cart.remove"))}</button></div>
      </div>
    `);
  }
  cartItems.innerHTML = rows.length ? rows.join("") : `<p class="cart-empty">${escapeHtml(i18n.t("cart.empty"))}</p>`;
  document.querySelector("#cart-seller").textContent = rows.length ? i18n.t("cart.store", { name: sellerName }) : "";
  try {
    localStorage.setItem("forma-cart", JSON.stringify([...cart]));
  } catch (error) {
    console.error("Не удалось сохранить корзину в этом браузере:", error);
  }
  document.querySelector("#cart-count").textContent = String(count);
  document.querySelector("#drawer-count").textContent = `(${count})`;
  document.querySelector("#cart-total").textContent = i18n.formatCurrency(total);
  document.querySelector("#checkout-open").disabled = count === 0;
}

function announce(message) {
  const toast = document.querySelector("#toast");
  toast.textContent = message;
  toast.classList.add("visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove("visible"), 2600);
}

function showOverlay() {
  document.querySelector("#overlay").hidden = false;
  document.body.classList.add("modal-open");
}

function hideOverlayIfClosed() {
  const drawerOpen = document.querySelector("#cart-drawer").classList.contains("open");
  const modalOpen = document.querySelector("#checkout-modal").classList.contains("open");
  if (!drawerOpen && !modalOpen) {
    document.querySelector("#overlay").hidden = true;
    document.body.classList.remove("modal-open");
  }
}

function openCart() {
  showOverlay();
  const drawer = document.querySelector("#cart-drawer");
  drawer.classList.add("open");
  drawer.setAttribute("aria-hidden", "false");
}

function closeCart() {
  const drawer = document.querySelector("#cart-drawer");
  drawer.classList.remove("open");
  drawer.setAttribute("aria-hidden", "true");
  hideOverlayIfClosed();
}

function openCheckout() {
  if (cart.size === 0) return;
  closeCart();
  showOverlay();
  const modal = document.querySelector("#checkout-modal");
  modal.classList.add("open");
  modal.setAttribute("aria-hidden", "false");
  document.querySelector('#checkout-form input[name="customer_name"]').focus();
}

function closeCheckout() {
  const modal = document.querySelector("#checkout-modal");
  modal.classList.remove("open");
  modal.setAttribute("aria-hidden", "true");
  hideOverlayIfClosed();
}

categoryFilters.addEventListener("click", (event) => {
  const button = event.target.closest("[data-category]");
  const allButton = event.target.closest("[data-category-all]");
  if (allButton) activeCategory = null;
  else if (button) activeCategory = button.dataset.category;
  else return;
  renderFilters();
  renderProducts();
});

document.addEventListener("kerben:languagechange", () => {
  if (usingDemoProducts) {
    products = getDemoProducts();
    document.querySelector("#catalog-notice").textContent = i18n.t("catalog.demo");
  }
  activeCategory = null;
  document.querySelector("#search-input").value = "";
  renderFilters();
  renderProducts();
  renderCart();
});

document.querySelector("#search-input").addEventListener("input", renderProducts);
document.querySelector("#sort-select").addEventListener("change", renderProducts);
productGrid.addEventListener("click", (event) => {
  const button = event.target.closest("[data-add]");
  if (!button) return;
  const id = Number(button.dataset.add);
  const product = products.find((item) => Number(item.id) === id);
  if (!product) return;
  const firstProduct = products.find((item) => Number(item.id) === Number(cart.keys().next().value));
  if (firstProduct && Number(firstProduct.seller_id) !== Number(product.seller_id)) {
    announce(i18n.t("cart.onlyOneSeller"));
    return;
  }
  const nextQuantity = (cart.get(id) || 0) + 1;
  if (nextQuantity > Number(product.stock)) {
    announce(i18n.t("cart.stock"));
    return;
  }
  cart.set(id, nextQuantity);
  renderCart();
  announce(i18n.t("cart.added"));
});

document.querySelector("#cart-items").addEventListener("click", (event) => {
  const remove = event.target.closest("[data-remove]");
  if (remove) {
    cart.delete(Number(remove.dataset.remove));
    renderCart();
    return;
  }
  const change = event.target.closest("[data-quantity]");
  if (!change) return;
  const id = Number(change.dataset.quantity);
  const next = (cart.get(id) || 0) + Number(change.dataset.change);
  const product = products.find((item) => Number(item.id) === id);
  if (next <= 0) cart.delete(id);
  else if (product && next <= Number(product.stock)) cart.set(id, next);
  else announce(i18n.t("cart.maxStock"));
  renderCart();
});

document.querySelector("#cart-open").addEventListener("click", openCart);
document.querySelector("#cart-close").addEventListener("click", closeCart);
document.querySelector("#checkout-open").addEventListener("click", openCheckout);
document.querySelector("#checkout-close").addEventListener("click", closeCheckout);
document.querySelector("#overlay").addEventListener("click", () => {
  closeCart();
  closeCheckout();
});
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape") {
    closeCart();
    closeCheckout();
  }
});

document.querySelector("#checkout-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.currentTarget;
  const errorBox = document.querySelector("#form-error");
  const submitButton = document.querySelector("#submit-order");
  const items = [...cart].map(([product_id, quantity]) => ({ product_id, quantity }));
  if (items.length === 0) {
    errorBox.textContent = i18n.t("checkout.empty");
    errorBox.hidden = false;
    return;
  }
  errorBox.hidden = true;
  submitButton.disabled = true;
  submitButton.querySelector("[data-i18n]").textContent = i18n.t("checkout.sending");
  const formData = new FormData(form);
  const order = Object.fromEntries(formData.entries());
  order.items = items;
  try {
    const response = await fetch("api/orders.php", {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify(order)
    });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error || i18n.t("checkout.error"));
    cart.clear();
    renderCart();
    form.reset();
    closeCheckout();
    announce(i18n.t("checkout.sent", { number: result.order_number }));
  } catch (error) {
    errorBox.textContent = i18n.apiMessage(error.message || i18n.t("checkout.contactError"));
    errorBox.hidden = false;
  } finally {
    submitButton.disabled = false;
    submitButton.querySelector("[data-i18n]").textContent = i18n.t("checkout.submit");
  }
});

loadProducts();