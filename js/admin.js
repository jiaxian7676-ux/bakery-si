import { requireSupabase } from "./supabase.js";
import { adminChangeOrderStatus, adminListDays, adminOrdersForDate, adminSetCapacity, adminSetOpen } from "./order-service.js";

const supabase = (() => { try { return requireSupabase(); } catch (error) { return null; } })();
const loginSection = document.querySelector("#login-section");
const managementSection = document.querySelector("#management-section");
const message = document.querySelector("#admin-message");
const capacityRows = document.querySelector("#capacity-rows");
const signOut = document.querySelector("#sign-out");
const validStatuses = ["confirmed", "preparing", "ready_for_pickup", "completed", "cancelled"];
const statusNames = { pending_confirmation: "待確認", confirmed: "已確認", preparing: "準備中", ready_for_pickup: "待取貨", completed: "已完成", cancelled: "已取消" };

function dateString(date) {
  const year = date.getFullYear();
  return `${year}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
}
function localToday() { return dateString(new Date()); }
function setMessage(text) { message.textContent = text; }
function requireAdmin(user) {
  if (user?.app_metadata?.role !== "bakery_admin") throw new Error("此帳號尚未設定 bakery_admin 權限。");
}

async function loadOrders(date) {
  document.querySelector("#orders-heading").textContent = `${date} 訂單明細`;
  const orders = await adminOrdersForDate(date);
  const list = document.querySelector("#order-list");
  if (!orders.length) { list.textContent = "此日期目前沒有訂單。"; return; }
  list.replaceChildren(...orders.map((order) => {
    const article = document.createElement("article");
    article.className = "admin-order";
    const title = document.createElement("h3");
    title.textContent = `${order.customer_name}｜${statusNames[order.status] || order.status}｜NT$${order.total}`;
    const detail = document.createElement("p");
    const itemSummary = (order.items || []).map((item) => `${item.name} × ${item.quantity}`).join("、");
    detail.textContent = `${order.customer_phone}・${order.fulfillment === "pickup" ? "門市自取" : "宅配"}・${itemSummary}${order.note ? `・備註：${order.note}` : ""}`;
    article.append(title, detail);
    if (!(["completed", "cancelled"].includes(order.status))) {
      const controls = document.createElement("div");
      controls.className = "admin-order-controls";
      const select = document.createElement("select");
      select.setAttribute("aria-label", "更新訂單狀態");
      for (const status of validStatuses) {
        const option = document.createElement("option"); option.value = status; option.textContent = statusNames[status];
        select.append(option);
      }
      const save = document.createElement("button"); save.type = "button"; save.className = "button button-dark"; save.textContent = "更新狀態";
      save.addEventListener("click", async () => {
        save.disabled = true;
        try { await adminChangeOrderStatus(order.id, select.value); setMessage("訂單狀態已更新。"); await loadOrders(date); await loadCapacities(date); }
        catch (error) { setMessage(error.message); save.disabled = false; }
      });
      controls.append(select, save); article.append(controls);
    }
    return article;
  }));
}

async function loadCapacities(selectedDate = localToday()) {
  const start = new Date(); start.setHours(0, 0, 0, 0);
  const end = new Date(start); end.setDate(end.getDate() + 30);
  const days = await adminListDays(dateString(start), dateString(end));
  capacityRows.replaceChildren(...days.map((day) => {
    const row = document.createElement("tr");
    const dateCell = document.createElement("td");
    const dateButton = document.createElement("button"); dateButton.type = "button"; dateButton.className = "text-button"; dateButton.textContent = day.pickup_date;
    dateButton.addEventListener("click", () => loadOrders(day.pickup_date).catch((error) => setMessage(error.message)));
    dateCell.append(dateButton);
    const maxCell = document.createElement("td"); const maxInput = document.createElement("input");
    maxInput.type = "number"; maxInput.min = "0"; maxInput.max = "10000"; maxInput.value = day.max_items; maxInput.setAttribute("aria-label", `${day.pickup_date} 每日最大件數`); maxCell.append(maxInput);
    const reserved = document.createElement("td"); reserved.textContent = day.reserved_items;
    const remaining = document.createElement("td"); remaining.textContent = day.remaining_items;
    const full = document.createElement("td"); full.textContent = day.is_full ? "是" : "否";
    const open = document.createElement("td"); open.textContent = day.is_open ? "開放" : "暫停";
    const actions = document.createElement("td"); actions.className = "capacity-actions";
    const save = document.createElement("button"); save.type = "button"; save.textContent = "更新上限";
    save.addEventListener("click", async () => {
      const value = Number(maxInput.value);
      if (!Number.isInteger(value) || value < 0) { setMessage("上限需為 0 或以上的整數。"); return; }
      try { await adminSetCapacity(day.pickup_date, value); setMessage("每日上限已更新；既有訂單保留不變。"); await loadCapacities(day.pickup_date); }
      catch (error) { setMessage(error.message); }
    });
    const toggle = document.createElement("button"); toggle.type = "button"; toggle.textContent = day.is_open ? "暫停接單" : "重新開放";
    toggle.addEventListener("click", async () => {
      try { await adminSetOpen(day.pickup_date, !day.is_open); setMessage(day.is_open ? "已暫停此日接單。" : "已重新開放此日預約。"); await loadCapacities(day.pickup_date); }
      catch (error) { setMessage(error.message); }
    });
    actions.append(save, toggle); row.append(dateCell, maxCell, reserved, remaining, full, open, actions);
    if (day.pickup_date === selectedDate) row.classList.add("selected-day");
    return row;
  }));
}

async function showManagement(user) {
  requireAdmin(user);
  loginSection.hidden = true; managementSection.hidden = false; signOut.hidden = false;
  await loadCapacities();
  await loadOrders(localToday());
}

document.querySelector("#login-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  if (!supabase) { setMessage("請先在 js/supabase-config.js 設定 Supabase URL 和 anon key。"); return; }
  const form = new FormData(event.currentTarget);
  try {
    const { data, error } = await supabase.auth.signInWithPassword({ email: form.get("email"), password: form.get("password") });
    if (error) throw error;
    await showManagement(data.user);
  } catch (error) { setMessage(error.message); }
});
signOut.addEventListener("click", async () => { await supabase.auth.signOut(); location.reload(); });

if (!supabase) setMessage("請先設定 js/supabase-config.js，並套用 Supabase migration。");
else supabase.auth.getUser().then(({ data, error }) => {
  if (error || !data.user) return;
  showManagement(data.user).catch((err) => setMessage(err.message));
});
