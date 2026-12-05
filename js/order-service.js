import { requireSupabase } from "./supabase.js";

function unwrap({ data, error }) {
  if (error) throw error;
  return data;
}

export async function getPickupDays(from, to) {
  return unwrap(await requireSupabase().rpc("get_pickup_days", { p_from: from, p_to: to }));
}

export async function getPickupCapacity(date) {
  return unwrap(await requireSupabase().rpc("get_pickup_capacity", { p_date: date, p_slot: "all" }));
}

export async function submitOrder({ pickupDate, customer, fulfillment, note, items }) {
  // The RPC recalculates products, price and capacity in PostgreSQL. The browser
  // only sends product IDs and requested quantities.
  return unwrap(await requireSupabase().rpc("create_bakery_order", {
    p_pickup_date: pickupDate,
    p_customer_name: customer.name,
    p_customer_phone: customer.phone,
    p_fulfillment: fulfillment,
    p_note: note,
    p_items: items.map(({ id, quantity }) => ({ product_id: id, quantity })),
    p_slot: "all",
  }));
}

export async function adminListDays(from, to) {
  return unwrap(await requireSupabase().rpc("admin_list_pickup_days", { p_from: from, p_to: to }));
}
export async function adminSetCapacity(date, maxItems) {
  return unwrap(await requireSupabase().rpc("admin_set_pickup_capacity", { p_date: date, p_max_items: maxItems }));
}
export async function adminSetOpen(date, open) {
  return unwrap(await requireSupabase().rpc("admin_set_pickup_open", { p_date: date, p_open: open }));
}
export async function adminOrdersForDate(date) {
  return unwrap(await requireSupabase().rpc("admin_orders_for_date", { p_date: date }));
}
export async function adminChangeOrderStatus(orderId, status) {
  return unwrap(await requireSupabase().rpc("admin_change_order_status", { p_order_id: orderId, p_status: status }));
}
