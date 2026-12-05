# 青禾麵包坊

繁體中文麵包店網站，使用原生 HTML、CSS、JavaScript ES modules 與 Supabase PostgreSQL。購物車保存在顧客瀏覽器；訂單、狀態和每日取貨容量由 Supabase 管理。

## 設定 Supabase

1. 在 Supabase 專案 SQL Editor 執行 `supabase/migrations/202612050001_daily_pickup_capacity.sql`。
2. 編輯 `js/supabase-config.js`，填入專案 Project URL 和公開 anon key。不可在前端放置 `service_role` key。
3. 使用 Supabase Auth 建立店家帳號，並由受信任的管理端將帳號 `app_metadata` 設為 `{"role":"bakery_admin"}`。不要從瀏覽器自行授予此角色。
4. 以本機靜態伺服器開啟專案（例如 VS Code Live Server），前台為 `index.html`，店家管理頁為 `admin.html`。

正式上線前，請確認 Supabase Auth、RLS 和網站來源網域都已依部署環境設定。前端只能使用 anon key；下單價格、有效訂單額度、訂單狀態及管理權限由 PostgreSQL 檢查。

## 每日取貨額度

- 新日期預設 25 件，所有商品共用同一額度，取貨時段目前固定為 `all`。
- 下單 RPC 在資料庫交易中鎖定取貨日期的額度列，再重新計算有效訂單件數並寫入訂單及明細。
- 待確認、已確認、準備中、待取貨狀態占用額度；已取消及已完成不占用。取消透過訂單狀態原子更新，同一訂單重複取消不會重複恢復。
- 日期可個別調整上限或暫停接單。降低上限不會刪除或取消既有訂單，並會阻止新單直到有足夠額度。
- `slot` 欄位保留未來拆分取貨時段的資料結構，目前不分時段計算。

管理員可在 `admin.html` 登入，查看未來 30 日額度、調整上限、暫停／重新開放日期、查看訂單及更新狀態。店家帳號需要 `bakery_admin` app metadata claim。

## 測試

資料庫功能測試位於 `supabase/tests/daily_capacity.test.sql`，使用 Supabase CLI 的 `supabase test db` 執行。測試會在 transaction 結束時 rollback，不會留下測試訂單。

併發驗證需在乾淨的測試資料庫上用兩個連線同時執行 `supabase/concurrency-attempt.sql`；預期一筆成功、一筆收到 `CAPACITY_EXCEEDED`，且該日 `reserved_items` 不會超過 25。該驗證需要實際 Supabase/PostgreSQL 連線。

## 專案結構

```text
bakery-site/
├── index.html
├── admin.html
├── style.css
├── js/
│   ├── products.js
│   ├── cart.js
│   ├── checkout.js
│   ├── order-service.js
│   ├── supabase-config.js
│   ├── supabase.js
│   └── admin.js
├── supabase/
│   ├── migrations/
│   └── tests/
├── images/
└── README.md
```
