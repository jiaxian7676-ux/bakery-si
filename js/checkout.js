import { formatPrice } from "./products.js";
import { getPickupDays, submitOrder } from "./order-service.js";

function localDateString(date) {
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

export function setupCheckout({ getItems, onComplete }) {
  const dialog = document.querySelector("#checkout-dialog");
  const form = document.querySelector("#checkout-form");
  const message = document.querySelector("#checkout-message");
  const dateSelect = document.querySelector("#pickup-date");
  const capacityMessage = document.querySelector("#pickup-capacity");
  const submitButton = form.querySelector('[type="submit"]');
  let pickupDays = [];

  async function refreshDays(selected = dateSelect.value) {
    const today = new Date();
    const lastDay = new Date(today);
    lastDay.setDate(lastDay.getDate() + 60);
    const days = await getPickupDays(localDateString(today), localDateString(lastDay));
    pickupDays = days;
    dateSelect.replaceChildren(...days.map((day) => {
      const option = document.createElement("option");
      option.value = day.pickup_date;
      const dateLabel = new Intl.DateTimeFormat("zh-TW", { dateStyle: "medium", timeZone: "UTC" }).format(new Date(`${day.pickup_date}T00:00:00Z`));
      option.textContent = day.accepting_orders
        ? `${dateLabel}（剩餘 ${day.remaining_items} 件）`
        : `${dateLabel}（${day.is_open ? "額滿" : "暫停預約"}）`;
      option.disabled = !day.accepting_orders;
      return option;
    }));
    const preferred = days.find((day) => day.pickup_date === selected && day.accepting_orders)
      || days.find((day) => day.accepting_orders);
    if (preferred) dateSelect.value = preferred.pickup_date;
    updateCapacityMessage();
  }

  function updateCapacityMessage() {
    const day = pickupDays.find(({ pickup_date }) => pickup_date === dateSelect.value);
    capacityMessage.textContent = day
      ? (day.accepting_orders
        ? `此日期尚可預訂 ${day.remaining_items} 件（每日上限 ${day.max_items} 件）。`
        : `此日期${day.is_open ? "已額滿" : "暫停預約"}，請選擇其他日期。`)
      : "目前沒有可預約日期，請稍後再試。";
    submitButton.disabled = !day?.accepting_orders;
  }

  dateSelect.addEventListener("change", updateCapacityMessage);
  document.querySelector("#checkout-button").addEventListener("click", async () => {
    message.textContent = "";
    submitButton.disabled = true;
    capacityMessage.textContent = "正在載入可預約日期…";
    dialog.showModal();
    try {
      await refreshDays();
    } catch (error) {
      capacityMessage.textContent = error.message;
    }
  });
  document.querySelector("#checkout-close").addEventListener("click", () => dialog.close());

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    const items = getItems();
    if (!items.length || !form.reportValidity()) return;
    const day = pickupDays.find(({ pickup_date }) => pickup_date === dateSelect.value);
    if (!day?.accepting_orders) {
      message.textContent = "此日期目前無法預約，請重新選擇日期。";
      await refreshDays();
      return;
    }
    const itemCount = items.reduce((sum, item) => sum + item.quantity, 0);
    if (itemCount > day.remaining_items) {
      message.textContent = `此日期剩餘 ${day.remaining_items} 件，請調整購物車數量。`;
      await refreshDays(dateSelect.value);
      return;
    }
    const data = new FormData(form);
    submitButton.disabled = true;
    submitButton.textContent = "送出中…";
    message.textContent = "";
    try {
      const order = await submitOrder({
        pickupDate: dateSelect.value,
        customer: { name: data.get("name").trim(), phone: data.get("phone").trim() },
        fulfillment: data.get("fulfillment"), note: data.get("note").trim(), items,
      });
      message.textContent = `訂單已建立（${order.id}），金額 ${formatPrice(order.total)}。我們會與您聯絡確認。`;
      onComplete();
      form.elements.name.value = "";
      form.elements.phone.value = "";
      form.elements.note.value = "";
      await refreshDays(dateSelect.value);
    } catch (error) {
      const detail = error.message || "未知錯誤";
      if (detail.includes("CAPACITY_EXCEEDED")) message.textContent = "這個日期的剩餘額度已變動，無法接受目前數量，請調整購物車後再送出。";
      else if (detail.includes("PICKUP_DATE_CLOSED")) message.textContent = "這個日期已暫停接單，請選擇其他日期。";
      else if (detail.includes("PICKUP_DATE_IN_PAST")) message.textContent = "取貨日期已過，請重新選擇日期。";
      else message.textContent = detail;
      try { await refreshDays(dateSelect.value); } catch { /* Keep the database error visible. */ }
    } finally {
      submitButton.textContent = "送出訂單";
      updateCapacityMessage();
    }
  });
}
