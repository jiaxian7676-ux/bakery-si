import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { SUPABASE_ANON_KEY, SUPABASE_URL } from "./supabase-config.js";

const configured = SUPABASE_URL.startsWith("https://") &&
  !SUPABASE_URL.includes("YOUR-PROJECT") && SUPABASE_ANON_KEY.length > 20 &&
  !SUPABASE_ANON_KEY.includes("YOUR_");

export const supabase = configured ? createClient(SUPABASE_URL, SUPABASE_ANON_KEY) : null;
export function requireSupabase() {
  if (!supabase) throw new Error("請先在 js/supabase-config.js 設定 Supabase 專案 URL 與 anon key。");
  return supabase;
}
