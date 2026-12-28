-- Run READ ONLY against a restored copy of TRACS, not live source.
-- Source schema checked against 2026-09-30 column-only export.
-- Export the two result sets as typed UTF-8 JSON or properly quoted CSV, preserving
-- nulls. Never write them to Git or a public web folder. Re-check actual backup
-- schema before executing, and confirm ShopId scope using aggregate counts only.

SELECT CAST(CustomerId AS nvarchar(40)) AS source_id,
       FirstName AS first_name, LastName AS last_name,
       CustomerName AS customer_name, CompanyName AS company_name,
       IsCustomerActive AS is_active, PhoneNumber AS phone,
       PrimaryEmail AS email, CustomerAddress AS address
FROM dbo.Customers
ORDER BY CustomerId;

SELECT CAST(VehicleId AS nvarchar(40)) AS source_id,
       CAST(CustomerId AS nvarchar(40)) AS customer_source_id,
       Vin AS vin, CAST([Year] AS nvarchar(20)) AS [year],
       Make AS make, Model AS model, CAST(NULL AS nvarchar(1)) AS trim,
       VehicleName AS vehicle_name, LicenseTag AS license_tag,
       LicenseState AS license_state, Engine AS engine,
       IsVehicleActive AS is_active, MostRecentOdometer AS mileage
FROM dbo.Vehicles
ORDER BY VehicleId;

-- Aggregate checks only. Blank IDs, duplicate IDs, orphan associations require review.
SELECT ShopId, COUNT_BIG(*) AS customers FROM dbo.Customers GROUP BY ShopId;
SELECT ShopId, COUNT_BIG(*) AS vehicles FROM dbo.Vehicles GROUP BY ShopId;
SELECT COUNT_BIG(*) AS customer_rows,
       COUNT_BIG(DISTINCT CustomerId) AS unique_ids FROM dbo.Customers;
SELECT COUNT_BIG(*) AS vehicle_rows,
       COUNT_BIG(DISTINCT VehicleId) AS unique_ids FROM dbo.Vehicles;
SELECT COUNT_BIG(*) AS unresolved_customer_links
FROM dbo.Vehicles v LEFT JOIN dbo.Customers c ON v.CustomerId = c.CustomerId
WHERE v.CustomerId IS NOT NULL AND c.CustomerId IS NULL;
