-- Test data only. These IDs must never become production defaults.
INSERT INTO warehouses VALUES ('10000000-0000-4000-8000-000000000001', 'test-home', '卧室衣柜', NULL, NULL, 0, 0, NULL);
INSERT INTO categories VALUES ('20000000-0000-4000-8000-000000000001', 'test-home', '床上用品', 0, 0, NULL);
INSERT INTO categories VALUES ('20000000-0000-4000-8000-000000000002', 'test-home', '厨房食品', 0, 0, NULL);
INSERT INTO item_types VALUES ('30000000-0000-4000-8000-000000000001', 'test-home', '20000000-0000-4000-8000-000000000001', '被套', 0, 0, NULL);
INSERT INTO item_types VALUES ('30000000-0000-4000-8000-000000000002', 'test-home', '20000000-0000-4000-8000-000000000002', '大米', 0, 0, NULL);
INSERT INTO attribute_definitions (id, home_id, name, selection_mode, created_at, updated_at, deleted_at) VALUES ('40000000-0000-4000-8000-000000000001', 'test-home', '适用季节', 'multiple', 0, 0, NULL);
INSERT INTO attribute_definitions (id, home_id, name, selection_mode, created_at, updated_at, deleted_at) VALUES ('40000000-0000-4000-8000-000000000002', 'test-home', '材质', 'multiple', 0, 0, NULL);
INSERT INTO attribute_definitions (id, home_id, name, selection_mode, created_at, updated_at, deleted_at) VALUES ('40000000-0000-4000-8000-000000000003', 'test-home', '触感', 'multiple', 0, 0, NULL);
INSERT INTO attribute_options (id, home_id, attribute_id, value, created_at, updated_at, deleted_at) VALUES ('50000000-0000-4000-8000-000000000001', 'test-home', '40000000-0000-4000-8000-000000000001', '秋', 0, 0, NULL);
INSERT INTO attribute_options (id, home_id, attribute_id, value, created_at, updated_at, deleted_at) VALUES ('50000000-0000-4000-8000-000000000002', 'test-home', '40000000-0000-4000-8000-000000000001', '冬', 0, 0, NULL);
INSERT INTO attribute_options (id, home_id, attribute_id, value, created_at, updated_at, deleted_at) VALUES ('50000000-0000-4000-8000-000000000003', 'test-home', '40000000-0000-4000-8000-000000000002', '聚酯纤维', 0, 0, NULL);
INSERT INTO attribute_options (id, home_id, attribute_id, value, created_at, updated_at, deleted_at) VALUES ('50000000-0000-4000-8000-000000000004', 'test-home', '40000000-0000-4000-8000-000000000003', '毛茸茸', 0, 0, NULL);
INSERT INTO type_attributes VALUES ('test-home', '30000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001');
INSERT INTO type_attributes VALUES ('test-home', '30000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000002');
INSERT INTO type_attributes VALUES ('test-home', '30000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000003');
INSERT INTO items (id, home_id, name, description, nfc_tag_id, warehouse_id, type_id, created_at, updated_at, deleted_at) VALUES ('60000000-0000-4000-8000-000000000001', 'test-home', '冬季绒面被套', NULL, NULL, '10000000-0000-4000-8000-000000000001', '30000000-0000-4000-8000-000000000001', 0, 0, NULL);
INSERT INTO items (id, home_id, name, description, nfc_tag_id, warehouse_id, type_id, created_at, updated_at, deleted_at) VALUES ('60000000-0000-4000-8000-000000000002', 'test-home', '东北大米', NULL, NULL, NULL, '30000000-0000-4000-8000-000000000002', 0, 0, NULL);
INSERT INTO item_attribute_values VALUES ('test-home', '60000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000001');
INSERT INTO item_attribute_values VALUES ('test-home', '60000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000001', '50000000-0000-4000-8000-000000000002');
INSERT INTO item_attribute_values VALUES ('test-home', '60000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000002', '50000000-0000-4000-8000-000000000003');
INSERT INTO item_attribute_values VALUES ('test-home', '60000000-0000-4000-8000-000000000001', '40000000-0000-4000-8000-000000000003', '50000000-0000-4000-8000-000000000004');

UPDATE items SET category_id = (SELECT category_id FROM item_types WHERE item_types.id = items.type_id);
UPDATE attribute_definitions SET category_id = '20000000-0000-4000-8000-000000000001';
