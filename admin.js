let csrfToken = "";
let activeAdminView = "orders";
const loginPanel = document.querySelector("#login-panel");
const ordersPanel = document.querySelector("#orders-panel");
const loginError = document.querySelector("#login-error");
const ordersError = document.querySelector("#orders-error");
const i18n = window.kerbenI18n;
const statuses = {
  new: "status.new",
  processing: "status.processing",
  shipped: "status.shipped",
  completed: "status.completed",
  cancelled: "status.cancelled"
};
const htmlEscape = (value) => String(value).replace(/[&<>"']/g, (character) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
})[character]);

async function adminRequest(payload) {
  const response = await fetch("api/admin.php", {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify(payload)
  });
  const result = await response.json();
  if (!response.ok) throw new Error(i18n.apiMessage(result.error || "Запрос не выполнен."));
  return result;
}

function showOrders() {
  loginPanel.hidden = true;
  ordersPanel.hidden = false;
  loadOrders();
}

async function loadOrders() {
  ordersError.hidden = true;
  try {
    const result = await adminRequest({ action: "orders", csrf: csrfToken });
    const list = document.querySelector("#orders-list");
    if (result.orders.length === 0) {
      list.innerHTML = `<p class="orders-empty">${htmlEscape(i18n.t("admin.emptyOrders"))}</p>`;
      return;
    }
    list.innerHTML = result.orders.map((order) => {
      const currentStatus = statuses[order.status] ? order.status : "new";
      const date = new Date(`${order.created_at.replace(" ", "T")}Z`).toLocaleString(i18n.locale);
      const paymentText = order.payment_status === "not_configured" ? i18n.t("admin.paymentDisabled") : i18n.t("admin.payment", { status: order.payment_status });
      const items = order.items.map((item) =>
        `<li>${htmlEscape(item.product_name)} — ${Number(item.quantity)} ${htmlEscape(i18n.t("common.units"))} × ${i18n.formatCurrency(Number(item.unit_price))}</li>`
      ).join("");
      const options = Object.entries(statuses).map(([value, label]) =>
        `<option value="${value}" ${currentStatus === value ? "selected" : ""}>${htmlEscape(i18n.t(label))}</option>`
      ).join("");
      return `<article class="order-card" data-order="${Number(order.id)}">
        <div class="order-top"><div><h2>${htmlEscape(i18n.t("admin.orderNumber", { number: order.order_number }))}</h2><span class="order-date">${htmlEscape(date)}</span></div><span class="order-status status-${currentStatus}">${htmlEscape(i18n.t(statuses[currentStatus]))}</span></div>
        <div class="order-content">
          <div class="order-contact"><b>${htmlEscape(i18n.t("admin.orderShop", { name: order.shop_name }))}</b><b>${htmlEscape(order.customer_name)}</b><a href="tel:${htmlEscape(order.phone)}">${htmlEscape(order.phone)}</a><span>${htmlEscape(order.address)}</span>${order.comment ? `<span>${htmlEscape(i18n.t("admin.comment"))}: ${htmlEscape(order.comment)}</span>` : ""}<span>${htmlEscape(paymentText)}</span></div>
          <div class="order-products"><b>${htmlEscape(i18n.t("admin.orderItems"))}</b><ul>${items}</ul></div>
        </div>
        <div class="order-bottom"><span class="order-total">${i18n.formatCurrency(Number(order.total))}</span><label>${htmlEscape(i18n.t("admin.status"))}<select data-status="${Number(order.id)}">${options}</select></label></div>
      </article>`;
    }).join("");
  } catch (error) {
    ordersError.textContent = error.message;
    ordersError.hidden = false;
    if (error.message === i18n.t("error.loginRequired") || error.message.includes("Сначала войдите")) {
      ordersPanel.hidden = true;
      loginPanel.hidden = false;
    }
  }
}

async function loadSellers() {
  ordersError.hidden = true;
  try {
    const result = await adminRequest({ action: "sellers", csrf: csrfToken });
    const list = document.querySelector("#sellers-list");
    if (result.sellers.length === 0) {
      list.innerHTML = `<p class="orders-empty">${htmlEscape(i18n.t("admin.emptySellers"))}</p>`;
      return;
    }
    list.innerHTML = result.sellers.map((seller) => {
      const date = new Date(`${seller.created_at.replace(" ", "T")}Z`).toLocaleString(i18n.locale);
      const status = {
        pending: "admin.pending",
        approved: "admin.approved",
        rejected: "admin.rejected",
        suspended: "admin.suspended"
      }[seller.status] || "admin.unknownStatus";
      const actions = seller.status === "pending" ? `
        <div class="seller-review-actions">
          <button class="approve-seller" type="button" data-seller-id="${Number(seller.id)}" data-seller-status="approved">${htmlEscape(i18n.t("admin.approve"))}</button>
          <button class="reject-seller" type="button" data-seller-id="${Number(seller.id)}" data-seller-status="rejected">${htmlEscape(i18n.t("admin.reject"))}</button>
        </div>` : seller.status === "approved" ? `
        <div class="seller-review-actions">
          <button class="reject-seller" type="button" data-seller-id="${Number(seller.id)}" data-seller-status="suspended">${htmlEscape(i18n.t("admin.suspend"))}</button>
        </div>` : seller.status === "suspended" ? `
        <div class="seller-review-actions">
          <button class="approve-seller" type="button" data-seller-id="${Number(seller.id)}" data-seller-status="approved">${htmlEscape(i18n.t("admin.resume"))}</button>
        </div>` : "";
      return `<article class="seller-review-card">
        <div><h2>${htmlEscape(seller.shop_name)}</h2><p><a href="mailto:${htmlEscape(seller.email)}">${htmlEscape(seller.email)}</a> · <a href="tel:${htmlEscape(seller.phone)}">${htmlEscape(seller.phone)}</a></p>${seller.description ? `<p>${htmlEscape(seller.description)}</p>` : ""}<p class="seller-review-status">${htmlEscape(i18n.t(status))} · ${htmlEscape(date)}</p></div>
        ${actions}
      </article>`;
    }).join("");
  } catch (error) {
    ordersError.textContent = error.message;
    ordersError.hidden = false;
  }
}

function setAdminView(view) {
  activeAdminView = view;
  const sellersView = view === "sellers";
  document.querySelector("#orders-list").hidden = sellersView;
  document.querySelector("#sellers-list").hidden = !sellersView;
  document.querySelector("#admin-view-title").textContent = i18n.t(sellersView ? "admin.sellerRequests" : "admin.orders");
  document.querySelectorAll("[data-admin-view]").forEach((button) => {
    const active = button.dataset.adminView === view;
    button.classList.toggle("active", active);
    button.setAttribute("aria-current", active ? "page" : "false");
  });
  if (sellersView) loadSellers();
  else loadOrders();
}

document.querySelector("#login-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const password = new FormData(event.currentTarget).get("password");
  loginError.hidden = true;
  try {
    const result = await adminRequest({ action: "login", password });
    csrfToken = result.csrf;
    showOrders();
    event.currentTarget.reset();
  } catch (error) {
    loginError.textContent = error.message;
    loginError.hidden = false;
  }
});

document.querySelector("#orders-list").addEventListener("change", async (event) => {
  const select = event.target.closest("[data-status]");
  if (!select) return;
  const previous = select.dataset.currentStatus || select.querySelector("option[selected]")?.value;
  select.disabled = true;
  ordersError.hidden = true;
  try {
    await adminRequest({
      action: "status",
      csrf: csrfToken,
      order_id: Number(select.dataset.status),
      status: select.value
    });
    announceStatus(i18n.t("admin.statusUpdated"));
    await loadOrders();
  } catch (error) {
    ordersError.textContent = error.message;
    ordersError.hidden = false;
    if (previous) select.value = previous;
    select.disabled = false;
  }
});

function announceStatus(message) {
  const notice = document.querySelector("#orders-error");
  notice.textContent = message;
  notice.hidden = false;
  notice.classList.add("success");
  setTimeout(() => {
    notice.classList.remove("success");
    notice.hidden = true;
  }, 2200);
}

document.querySelector("#sellers-list").addEventListener("click", async (event) => {
 const button = event.target.closest("[data-seller-id]");
 if (!button) return;
 button.disabled = true;
 ordersError.hidden = true;
 try {
   await adminRequest({
     action: "seller_status",
     csrf: csrfToken,
     seller_id: Number(button.dataset.sellerId),
     status: button.dataset.sellerStatus
   });
   await loadSellers();
 } catch (error) {
   ordersError.textContent = error.message;
   ordersError.hidden = false;
   button.disabled = false;
 }
});

document.querySelectorAll("[data-admin-view]").forEach((button) => {
 button.addEventListener("click", () => setAdminView(button.dataset.adminView));
});

document.querySelector("#refresh-orders").addEventListener("click", () => {
 if (activeAdminView === "sellers") loadSellers();
 else loadOrders();
});
document.querySelector("#logout").addEventListener("click", async () => {
  try {
    await adminRequest({ action: "logout", csrf: csrfToken });
  } catch (error) {
    ordersError.textContent = error.message;
    ordersError.hidden = false;
    return;
  }
  csrfToken = "";
  ordersPanel.hidden = true;
  loginPanel.hidden = false;
});

document.addEventListener("kerben:languagechange", () => {
  if (!ordersPanel.hidden) {
    if (activeAdminView === "sellers") loadSellers();
    else loadOrders();
  }
});
