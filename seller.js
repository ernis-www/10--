let sellerCsrf = "";
let sellerProfile = null;
const authPanel = document.querySelector("#auth-panel");
const dashboard = document.querySelector("#dashboard");
const i18n = window.kerbenI18n;
const statuses = {
  new: "status.new",
  processing: "status.processing",
  shipped: "status.shipped",
  completed: "status.completed",
  cancelled: "status.cancelled"
};
const statusLabel = (status) => i18n.t(statuses[status] || "status.new");
const escapeText = (value) => String(value).replace(/[&<>"']/g, (character) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[character]);

async function sellerRequest(data, multipart) {
  const options = {
    method: "POST",
    headers: { Accept: "application/json" },
    body: multipart ? data : JSON.stringify(data)
  };
  if (!multipart) options.headers["Content-Type"] = "application/json";
  const response = await fetch("api/seller.php", options);
  const result = await response.json();
  if (!response.ok) throw new Error(i18n.apiMessage(result.error || "Запрос не выполнен."));
  return result;
}

function showAuthError(id, message) {
  const element = document.querySelector(id);
  element.textContent = message;
  element.hidden = false;
}

function showSeller(profile, csrf) {
  sellerProfile = profile;
  sellerCsrf = csrf;
  authPanel.hidden = true;
  dashboard.hidden = false;
  document.querySelector("#seller-shop-name").textContent = profile.shop_name;
  document.querySelector("#seller-email").textContent = profile.email || "";
  const status = document.querySelector("#seller-status");
  status.className = `seller-status ${profile.status}`;
  if (profile.status === "pending") {
    status.textContent = i18n.t("seller.pending");
    document.querySelector("#seller-workspace").hidden = true;
  } else if (profile.status === "rejected") {
    status.textContent = i18n.t("seller.rejected");
    document.querySelector("#seller-workspace").hidden = true;
  } else if (profile.status === "suspended") {
    status.textContent = i18n.t("seller.suspended");
    document.querySelector("#seller-workspace").hidden = true;
  } else if (profile.status === "approved") {
    status.textContent = i18n.t("seller.show");
    document.querySelector("#seller-workspace").hidden = false;
    loadSellerData();
  }
}

async function loadSellerData() {
  await Promise.all([loadProducts(), loadOrders()]);
}

async function loadProducts() {
  const list = document.querySelector("#seller-products");
  const error = document.querySelector("#product-error");
  error.hidden = true;
  try {
    const result = await sellerRequest({ action: "products", csrf: sellerCsrf });
    document.querySelector("#seller-product-count").textContent = i18n.productCount(result.products.length);
    if (!result.products.length) {
      list.innerHTML = `<p class="seller-empty">${escapeText(i18n.t("seller.productEmpty"))}</p>`;
      return;
    }
    list.innerHTML = result.products.map((product) => `
      <article class="seller-product-card">
        <img src="${escapeText(product.image)}" alt="">
        <div class="seller-product-info">
          <b>${escapeText(product.name)}</b>
          <small>${i18n.formatCurrency(Number(product.price))} · ${Number(product.stock)} ${escapeText(i18n.t("seller.units"))}</small>
          <span class="seller-product-state ${Number(product.is_active) ? "" : "off"}">${escapeText(i18n.t(Number(product.is_active) ? "seller.published" : "seller.hidden"))}</span>
        </div>
        ${Number(product.is_active) ? `<button class="seller-product-hide" type="button" data-deactivate="${Number(product.id)}">${escapeText(i18n.t("seller.hide"))}</button>` : ""}
      </article>
    `).join("");
  } catch (error) {
    showAuthError("#product-error", error.message);
  }
}

async function loadOrders() {
  const list = document.querySelector("#seller-orders");
  const errorBox = document.querySelector("#orders-error");
  errorBox.hidden = true;
  try {
    const result = await sellerRequest({ action: "orders", csrf: sellerCsrf });
    if (!result.orders.length) {
      list.innerHTML = `<p class="seller-empty">${escapeText(i18n.t("seller.orderCount"))}</p>`;
      return;
    }
    list.innerHTML = result.orders.map((order) => {
      const currentStatus = statuses[order.status] ? order.status : "new";
      const date = new Date(`${order.created_at.replace(" ", "T")}Z`).toLocaleString(i18n.locale);
      const items = order.items.map((item) =>
        `<li>${escapeText(item.product_name)} — ${Number(item.quantity)} ${escapeText(i18n.t("seller.units"))} × ${i18n.formatCurrency(Number(item.unit_price))}</li>`
      ).join("");
      const options = Object.entries(statuses).map(([value, label]) =>
        `<option value="${value}" ${currentStatus === value ? "selected" : ""}>${escapeText(i18n.t(label))}</option>`
      ).join("");
      return `<article class="seller-order">
        <div class="seller-order-head"><div><b>${escapeText(i18n.t("seller.order", { number: order.order_number }))}</b><br><small>${escapeText(date)}</small></div><b>${escapeText(statusLabel(currentStatus))}</b></div>
        <div class="seller-order-body">
          <div><b>${escapeText(order.customer_name)}</b><br><a href="tel:${escapeText(order.phone)}">${escapeText(order.phone)}</a><br>${escapeText(order.address)}${order.comment ? `<br>${escapeText(i18n.t("seller.comment"))}: ${escapeText(order.comment)}` : ""}<span class="payment-disabled">${escapeText(i18n.t("seller.paymentDisabled"))}</span></div>
          <ul>${items}</ul>
        </div>
        <div class="seller-order-foot"><span class="seller-order-total">${i18n.formatCurrency(Number(order.total))}</span><label>${escapeText(i18n.t("seller.status"))}<select data-order-status="${Number(order.id)}" data-previous="${currentStatus}">${options}</select></label></div>
      </article>`;
    }).join("");
  } catch (error) {
    showAuthError("#orders-error", error.message);
  }
}

document.querySelectorAll("[data-auth-tab]").forEach((tab) => {
  tab.addEventListener("click", () => {
    const register = tab.dataset.authTab === "register";
    document.querySelectorAll("[data-auth-tab]").forEach((item) => {
      const active = item === tab;
      item.classList.toggle("active", active);
      item.setAttribute("aria-selected", String(active));
    });
    document.querySelector("#login-form").hidden = register;
    document.querySelector("#register-form").hidden = !register;
  });
});

document.querySelector("#login-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.currentTarget;
  document.querySelector("#login-error").hidden = true;
  try {
    const result = await sellerRequest({ action: "login", ...Object.fromEntries(new FormData(form).entries()) });
    showSeller(result.profile, result.csrf);
    form.reset();
  } catch (error) {
    showAuthError("#login-error", error.message);
  }
});

document.querySelector("#register-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.currentTarget;
  const error = document.querySelector("#register-error");
  error.hidden = true;
  const data = Object.fromEntries(new FormData(form).entries());
  if (data.password !== data.password_confirm) {
    showAuthError("#register-error", i18n.t("seller.passwordMismatch"));
    return;
  }
  delete data.password_confirm;
  data.action = "register";
  try {
    const result = await sellerRequest(data);
    showSeller(result.profile, result.csrf);
    form.reset();
  } catch (requestError) {
    showAuthError("#register-error", requestError.message);
  }
});

document.querySelector("#product-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = event.currentTarget;
  const error = document.querySelector("#product-error");
  const button = document.querySelector("#product-submit");
  error.hidden = true;
  const image = form.elements.image.files[0];
  if (!image || image.size > 5 * 1024 * 1024) {
    showAuthError("#product-error", i18n.t("seller.imageTooLarge"));
    return;
  }
  const data = new FormData(form);
  data.append("action", "save_product");
  data.append("csrf", sellerCsrf);
  button.disabled = true;
  try {
    await sellerRequest(data, true);
    form.reset();
    await loadProducts();
  } catch (requestError) {
    showAuthError("#product-error", requestError.message);
  } finally {
    button.disabled = false;
  }
});

document.querySelector("#seller-products").addEventListener("click", async (event) => {
  const button = event.target.closest("[data-deactivate]");
  if (!button) return;
  button.disabled = true;
  try {
    await sellerRequest({ action: "deactivate_product", csrf: sellerCsrf, product_id: Number(button.dataset.deactivate) });
    await loadProducts();
  } catch (error) {
    button.disabled = false;
    showAuthError("#product-error", error.message);
  }
});

document.querySelector("#seller-orders").addEventListener("change", async (event) => {
  const select = event.target.closest("[data-order-status]");
  if (!select) return;
  const previous = select.dataset.previous;
  select.disabled = true;
  try {
    await sellerRequest({
      action: "order_status",
      csrf: sellerCsrf,
      order_id: Number(select.dataset.orderStatus),
      status: select.value
    });
    await loadOrders();
  } catch (error) {
    select.value = previous;
    select.disabled = false;
    showAuthError("#orders-error", error.message);
  }
});

document.querySelector("#refresh-seller").addEventListener("click", loadSellerData);
document.querySelector("#seller-logout").addEventListener("click", async () => {
  try {
    await sellerRequest({ action: "logout", csrf: sellerCsrf });
    sellerCsrf = "";
    sellerProfile = null;
    dashboard.hidden = true;
    authPanel.hidden = false;
  } catch (error) {
    showAuthError("#orders-error", error.message);
  }
});

async function restoreSellerSession() {
  try {
    const result = await sellerRequest({ action: "me" });
    if (result.authenticated) showSeller(result.profile, result.csrf);
  } catch (error) {
    console.error("Не удалось восстановить сессию продавца:", error);
  }
}

restoreSellerSession();

document.addEventListener("kerben:languagechange", () => {
  if (sellerProfile) showSeller(sellerProfile, sellerCsrf);
});
