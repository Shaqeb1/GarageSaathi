-- Synthetic development seed for Classic Automotive (safe disposable data only; no real PII).
-- All monetary amounts are integer paise (INR * 100).

INSERT OR IGNORE INTO shops (id, code, name, city, timezone, is_active, created_at) VALUES
  ('shop_1', 'SHOP-1', 'Shop 1 · Main Workshop', 'Mumbai', 'Asia/Kolkata', 1, '2026-12-07T04:00:00.000Z'),
  ('shop_2', 'SHOP-2', 'Shop 2 · East Bay', 'Mumbai', 'Asia/Kolkata', 1, '2026-12-07T04:00:00.000Z'),
  ('shop_3', 'SHOP-3', 'Shop 3 · Express Wash & Service', 'Mumbai', 'Asia/Kolkata', 1, '2026-12-07T04:00:00.000Z');

INSERT OR IGNORE INTO users_profiles (id, firebase_uid, display_name, role, assigned_shop_id, is_active, created_at) VALUES
  ('usr_owner_demo', 'dev-owner-uid', 'Owner Demo', 'OWNER_ADMIN', NULL, 1, '2026-12-07T04:00:00.000Z'),
  ('usr_mgr_shop1', 'dev-mgr-shop1-uid', 'Shop 1 Lead Demo', 'SHOP_MANAGER', 'shop_1', 1, '2026-12-07T04:00:00.000Z'),
  ('usr_mgr_shop2', 'dev-mgr-shop2-uid', 'Shop 2 Lead Demo', 'SHOP_MANAGER', 'shop_2', 1, '2026-12-07T04:00:00.000Z'),
  ('usr_disabled_demo', 'dev-disabled-uid', 'Disabled Staff Demo', 'SHOP_MANAGER', 'shop_1', 0, '2026-12-07T04:00:00.000Z');

INSERT OR IGNORE INTO customers (id, name, phone_last4, created_at) VALUES
  ('cust_demo_1', 'Ravi Mehta (Demo)', '0101', '2026-12-07T04:10:00.000Z'),
  ('cust_demo_2', 'Asha Patil (Demo)', '0102', '2026-12-07T04:10:00.000Z'),
  ('cust_demo_3', 'Arjun Shah (Demo)', '0103', '2026-12-07T04:10:00.000Z'),
  ('cust_demo_4', 'Neha Kulkarni (Demo)', '0104', '2026-12-07T04:10:00.000Z'),
  ('cust_demo_5', 'Kunal Das (Demo)', '0105', '2026-12-07T04:10:00.000Z'),
  ('cust_demo_6', 'Aman Joshi (Demo)', '0106', '2026-12-07T04:10:00.000Z');

INSERT OR IGNORE INTO vehicles (id, customer_id, registration_display, registration_normalized, make_model, segment, created_at) VALUES
  ('veh_demo_1', 'cust_demo_1', 'MH02 DK 4281', 'MH02DK4281', 'Maruti Suzuki Swift', 'HATCHBACK', '2026-12-07T04:15:00.000Z'),
  ('veh_demo_2', 'cust_demo_2', 'MH02 EF 7124', 'MH02EF7124', 'Hyundai Creta', 'COMPACT_SUV', '2026-12-07T04:15:00.000Z'),
  ('veh_demo_3', 'cust_demo_3', 'MH03 CJ 9056', 'MH03CJ9056', 'Tata Nexon', 'COMPACT_SUV', '2026-12-07T04:15:00.000Z'),
  ('veh_demo_4', 'cust_demo_4', 'MH02 BP 1642', 'MH02BP1642', 'Honda City', 'SEDAN', '2026-12-07T04:15:00.000Z'),
  ('veh_demo_5', 'cust_demo_5', 'MH04 JM 1542', 'MH04JM1542', 'Mahindra XUV 3XO', 'COMPACT_SUV', '2026-12-07T04:15:00.000Z'),
  ('veh_demo_6', 'cust_demo_6', 'MH01 DB 6619', 'MH01DB6619', 'Hyundai i20', 'HATCHBACK', '2026-12-07T04:15:00.000Z');

INSERT OR IGNORE INTO job_cards (
  id, job_number, shop_id, vehicle_id, customer_id, business_date, stage,
  complaint_summary, promised_at, is_overdue, estimated_total_paise,
  created_by_user_id, created_at, updated_at
) VALUES
  ('job_demo_184', 184, 'shop_1', 'veh_demo_1', 'cust_demo_1', '2026-12-07', 'WAITING_FOR_PARTS', 'Front brake noise and vibration', '11:30 AM', 1, 550000, 'usr_mgr_shop1', '2026-12-07T04:30:00.000Z', '2026-12-07T05:00:00.000Z'),
  ('job_demo_185', 185, 'shop_1', 'veh_demo_2', 'cust_demo_2', '2026-12-07', 'WORK_IN_PROGRESS', 'Periodic service and battery check', '2:00 PM', 0, 720000, 'usr_mgr_shop1', '2026-12-07T04:40:00.000Z', '2026-12-07T05:10:00.000Z'),
  ('job_demo_186', 186, 'shop_1', 'veh_demo_3', 'cust_demo_3', '2026-12-07', 'WAITING_APPROVAL', 'Cooling and compressor inspection', '3:00 PM', 0, 940000, 'usr_mgr_shop1', '2026-12-07T04:50:00.000Z', '2026-12-07T05:20:00.000Z'),
  ('job_demo_181', 181, 'shop_1', 'veh_demo_4', 'cust_demo_4', '2026-12-07', 'READY_FOR_DELIVERY', 'Brake pad replacement', '1:30 PM', 0, 480000, 'usr_mgr_shop1', '2026-12-07T04:20:00.000Z', '2026-12-07T05:30:00.000Z'),
  ('job_demo_189', 189, 'shop_2', 'veh_demo_5', 'cust_demo_5', '2026-12-07', 'QUALITY_CHECK_AND_WASH', 'Front suspension inspection', '3:30 PM', 0, 610000, 'usr_mgr_shop2', '2026-12-07T05:00:00.000Z', '2026-12-07T05:40:00.000Z'),
  ('job_demo_191', 191, 'shop_3', 'veh_demo_6', 'cust_demo_6', '2026-12-07', 'READY_FOR_DELIVERY', 'Rear wiper replacement', '2:30 PM', 0, 125000, 'usr_owner_demo', '2026-12-07T05:10:00.000Z', '2026-12-07T05:50:00.000Z');

INSERT OR IGNORE INTO wash_orders (
  id, wash_number, shop_id, registration_display, registration_normalized,
  package_name, amount_paise, stage, business_date, created_at
) VALUES
  ('wash_demo_29', 29, 'shop_1', 'MH02 TT 2019', 'MH02TT2019', 'Foam wash', 45000, 'WAITING', '2026-12-07', '2026-12-07T05:15:00.000Z'),
  ('wash_demo_28', 28, 'shop_1', 'MH02 GK 3217', 'MH02GK3217', 'Full wash', 75000, 'WASHING_AND_DRYING', '2026-12-07', '2026-12-07T05:05:00.000Z'),
  ('wash_demo_27', 27, 'shop_1', 'MH02 CC 5510', 'MH02CC5510', 'Exterior wash', 35000, 'READY_FOR_PICKUP', '2026-12-07', '2026-12-07T04:55:00.000Z'),
  ('wash_demo_30', 30, 'shop_2', 'MH04 DF 2091', 'MH04DF2091', 'Exterior wash', 35000, 'WASHING_AND_DRYING', '2026-12-07', '2026-12-07T05:10:00.000Z');

INSERT OR IGNORE INTO cash_register_summaries (
  id, shop_id, business_date, opening_paise, cash_collected_paise,
  upi_collected_paise, cash_expenses_paise, pending_dues_paise
) VALUES
  ('cash_shop1_20261207', 'shop_1', '2026-12-07', 500000, 1244000, 1241000, 50000, 320000),
  ('cash_shop2_20261207', 'shop_2', '2026-12-07', 300000, 680000, 840000, 25000, 90000),
  ('cash_shop3_20261207', 'shop_3', '2026-12-07', 200000, 270000, 410000, 20000, 0);
