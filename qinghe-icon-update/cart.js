import { products, formatPrice } from "./products.js";
import { setupCheckout } from "./checkout.js";

const STORAGE_KEY = "qinghe-bakery-cart";
let cart = loadCart();
const productList = document.querySelector("#product-list");
const cartPanel = document.querySelector("#cart-panel");

const CART_ICON = `<svg class="action-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><circle cx="9" cy="21" r="1"/><circle cx="20" cy="21" r="1"/><path d="M1 1h4l2.68 13.39a2 2 0 0 0 2 1.61h9.72a2 2 0 0 0 2-1.61L23 6H6"/></svg>`;
const CHECK_ICON = `<svg class="action-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m5 12 4 4L19 6"/></svg>`;
const TRASH_ICON = `<svg class="action-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M3 6h18M8 6V4h8v2m-9 0 1 14h8l1-14M10 11v5m4-5v5"/></svg>`;

function loadCart() {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY) || "{}");
    return Object.fromEntries(Object.entries(saved).filter(([id, quantity]) => products.some((item) => item.id === id) && Number.isInteger(quantity) && quantity > 0));
  } catch { return {}; }
}
function saveCart() { localStorage.setItem(STORAGE_KEY, JSON.stringify(cart)); }
function cartItems() { return products.filter(({ id }) => cart[id]).map((product) => ({ ...product, quantity: cart[product.id] })); }

productList.innerHTML = products.map((product) => `
  <article class="product-card">
    <img src="${product.image}" alt="${product.name}" loading="lazy">
    <div class="product-info"><h3>${product.name}</h3><p>${product.description}</p>
      <div class="product-buy"><span class="price">${formatPrice(product.price)}</span><button class="button button-dark add-to-cart-button" type="button" data-add="${product.id}" aria-label="加入購物車：${product.name}" title="加入購物車">${CART_ICON}</button></div>
    </div>
  </article>`).join("");

productList.addEventListener("click", (event) => {
  const button = event.target.closest("[data-add]");
  if (!button) return;
  cart[button.dataset.add] = (cart[button.dataset.add] || 0) + 1;
  saveCart(); renderCart();
  button.innerHTML = CHECK_ICON;
  button.setAttribute("aria-label", `${products.find((item) => item.id === button.dataset.add)?.name || "商品"}已加入購物車`);
  button.title = "已加入購物車";
  setTimeout(() => {
    if (!button.isConnected) return;
    button.innerHTML = CART_ICON;
    button.setAttribute("aria-label", `加入購物車：${products.find((item) => item.id === button.dataset.add)?.name || "商品"}`);
    button.title = "加入購物車";
  }, 900);
});

function renderCart() {
  const items = cartItems();
  document.querySelector("#cart-count").textContent = items.reduce((sum, item) => sum + item.quantity, 0);
  document.querySelector("#cart-items").innerHTML = items.length ? items.map((item) => `
    <div class="cart-row"><strong>${item.name}</strong><span>${formatPrice(item.price * item.quantity)}</span>
      <small>${formatPrice(item.price)}／個</small><div class="quantity-controls">
        <button type="button" data-change="-1" data-id="${item.id}" aria-label="減少${item.name}數量">−</button><span>${item.quantity}</span>
        <button type="button" data-change="1" data-id="${item.id}" aria-label="增加${item.name}數量">＋</button>
        <button type="button" data-remove="${item.id}" aria-label="移除${item.name}" title="移除商品" class="remove-button icon-action-button">${TRASH_ICON}</button>
      </div></div>`).join("") : '<p class="empty-cart">購物車目前是空的。</p>';
  document.querySelector("#cart-total").textContent = formatPrice(items.reduce((sum, item) => sum + item.price * item.quantity, 0));
  document.querySelector("#checkout-button").disabled = !items.length;
}

document.querySelector("#cart-items").addEventListener("click", (event) => {
  const control = event.target.closest("[data-remove], [data-change]");
  if (!control) return;
  const { change, id, remove } = control.dataset;
  if (remove) delete cart[remove];
  else if (change && id) { cart[id] = (cart[id] || 0) + Number(change); if (cart[id] <= 0) delete cart[id]; }
  else return;
  saveCart(); renderCart();
});
const toggle = document.querySelector("#cart-toggle");
toggle.addEventListener("click", () => {
  const opening = cartPanel.hidden;
  cartPanel.hidden = !opening;
  toggle.setAttribute("aria-expanded", String(opening));
});
document.querySelector("#cart-close").addEventListener("click", () => { cartPanel.hidden = true; toggle.setAttribute("aria-expanded", "false"); });
setupCheckout({ getItems: cartItems, onComplete: () => { cart = {}; saveCart(); renderCart(); } });
renderCart();
