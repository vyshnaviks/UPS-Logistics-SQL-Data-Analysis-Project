create database ups_logistics;
use ups_logistics;
select * from Orders;

-- Task 1: Data Cleaning 
-- 1.1 Find and delete Duplicates order_id
DELETE FROM orders
WHERE Order_ID IN (
    SELECT Order_ID
    FROM (
        SELECT Order_ID
        FROM orders
        GROUP BY Order_ID
        HAVING COUNT(*) > 1
    ) t
);

-- 1.2 Replace NULL Traffic_Delay_Min with route average
select * from routes;
select Route_ID, avg(Traffic_Delay_Min) from routes group by Route_ID;
UPDATE routes r
JOIN (
    SELECT Route_ID, AVG(Traffic_Delay_Min) AS avg_delay
    FROM routes
    WHERE Traffic_Delay_Min IS NOT NULL
    GROUP BY Route_ID
) t
ON r.Route_ID = t.Route_ID
SET r.Traffic_Delay_Min = t.avg_delay
WHERE r.Traffic_Delay_Min IS NULL;

-- 1.3 Convert all data columns to YYYY-MM-DD
UPDATE orders
SET 
    Order_Date = DATE(Order_Date),
    Expected_Delivery_Date = DATE(Expected_Delivery_Date),
    Actual_Delivery_Date = DATE(Actual_Delivery_Date);
select* from orders;

-- 1.4 Flag records where delivery is before order date
SELECT *
FROM orders
WHERE Actual_Delivery_Date < Order_Date;

-- Task 2: Delivery Delay Analysis
-- 2.1 Calculate delivery delay
SELECT 
    Order_ID,
    DATEDIFF(Actual_Delivery_Date, Expected_Delivery_Date) AS Delay_Days
FROM orders;

-- 2.2 Top 10 delayed routes(avg delay days)
SELECT 
    Route_ID,
    AVG(DATEDIFF(Actual_Delivery_Date, Expected_Delivery_Date)) AS Avg_Delay_Days
FROM orders
GROUP BY Route_ID
ORDER BY Avg_Delay_Days DESC
LIMIT 10;

-- 2.3 Rank orders by delay within each warehouse(Window Function)
select * from orders;
SELECT 
    Order_ID,
    Warehouse_ID,
    DATEDIFF(Actual_Delivery_Date, Order_Date) AS Delay_Days,
    RANK() OVER (
        PARTITION BY Warehouse_ID 
        ORDER BY DATEDIFF(Actual_Delivery_Date, Order_Date) DESC
    ) AS Delay_Rank
FROM orders;

-- Task 3 : Route Optimization Insights
-- 3.1 Claculate route metrics
select * from routes;
select * from orders;
SELECT 
    r.Route_ID,
    AVG(DATEDIFF(o.Actual_Delivery_Date, o.Order_Date)) AS Avg_Delivery_Days,
    r.Traffic_Delay_Min AS Avg_Traffic_Delay,
    (r.Distance_KM / r.Average_Travel_Time_Min) AS Efficiency_Ratio
FROM routes r
JOIN orders o
ON r.Route_ID = o.Route_ID
GROUP BY 
    r.Route_ID,
    r.Traffic_Delay_Min,
    r.Distance_KM,
    r.Average_Travel_Time_Min;

-- 3.2 Worst efficiency routes
SELECT 
    Route_ID,
    Distance_KM / Average_Travel_Time_Min AS Efficiency_Ratio
FROM routes
ORDER BY Efficiency_Ratio ASC
LIMIT 3;

-- 3.3 Routes with >20% delayed shipments. 
SELECT 
    Route_ID,
    COUNT(*) AS Total_Shipments,
    SUM(CASE WHEN Delivery_Status = 'Delayed' THEN 1 ELSE 0 END) AS Delayed_Shipments,
    (SUM(CASE WHEN Delivery_Status = 'Delayed' THEN 1 ELSE 0 END) * 100.0 / COUNT(*)) AS Delay_Percentage
FROM orders
GROUP BY Route_ID
HAVING Delay_Percentage > 20;

-- Task 4:  Warehouse Performance 
select * from deliveryagents;
select * from warehouses;
-- 4.1 Top 3 warehouses with the highest average processing time. 
SELECT *
FROM warehouses
ORDER BY Processing_Time_Min DESC
LIMIT 3;

-- 4.2 Total vs Delayed Shipments
SELECT 
    Warehouse_ID,
    COUNT(Order_ID) AS Total_Shipments,
    SUM(CASE WHEN Delivery_Status = 'Delayed' THEN 1 ELSE 0 END) AS Delayed_Shipments
FROM orders
GROUP BY Warehouse_ID;

-- 4.3  Use CTEs to find bottleneck warehouses where processing time > global average. 
WITH warehouse_avg AS (
    SELECT Warehouse_ID, AVG(Processing_Time_Min) AS avg_proc
    FROM warehouses
    GROUP BY Warehouse_ID
),
global_avg AS (
    SELECT AVG(avg_proc) AS global_avg_proc
    FROM warehouse_avg
)
SELECT w.Warehouse_ID, w.avg_proc
FROM warehouse_avg w
JOIN global_avg g
ON w.avg_proc > g.global_avg_proc;

-- 4.4  Rank warehouses based on on-time delivery percentage. 
SELECT 
    Warehouse_ID,
    (SUM(CASE WHEN Actual_Delivery_Date <= Expected_Delivery_Date THEN 1 ELSE 0 END) 
     * 100.0 / COUNT(*)) AS On_Time_Percentage,
    RANK() OVER (
        ORDER BY 
        (SUM(CASE WHEN Actual_Delivery_Date <= Expected_Delivery_Date THEN 1 ELSE 0 END) 
         * 100.0 / COUNT(*)) DESC
    ) AS Warehouse_Rank
FROM orders
GROUP BY Warehouse_ID;

-- Task 5: Delivery Agent Performance
-- 5.1 Rank agent per route
select * from shipment_tracking;
select * from deliveryagents;
select * from routes;
SELECT 
    Agent_ID,
    Route_ID,
    On_Time_Percentage,
    RANK() OVER (PARTITION BY Route_ID ORDER BY On_Time_Percentage DESC) AS Rank_No
FROM deliveryagents;

-- 5.2 Agents with on-time % < 80
SELECT *
FROM deliveryagents
WHERE On_Time_Percentage < 80;

-- 5.3 Avg speed : Top 5 vs Bottom 5
SELECT 'Top 5' AS Category, AVG(Avg_Speed_KM_HR) AS Avg_Speed
FROM (
    SELECT Avg_Speed_KM_HR
    FROM deliveryagents
    ORDER BY On_Time_Percentage DESC
    LIMIT 5
) t
UNION ALL
SELECT 'Bottom 5', AVG(Avg_Speed_KM_HR)
FROM (
    SELECT Avg_Speed_KM_HR
    FROM deliveryagents
    ORDER BY On_Time_Percentage ASC
    LIMIT 5
) b;

-- Task 6: Shipment tracking Analytics
-- 6.1 Last Checkpoint per order
SELECT s.Order_ID, s.Checkpoint, s.Checkpoint_Time
FROM shipment_tracking s
WHERE s.Checkpoint_Time = (
    SELECT MAX(s2.Checkpoint_Time)
    FROM shipment_tracking s2
    WHERE s2.Order_ID = s.Order_ID
);

-- 6.2 Most common delay reasons
SELECT 
    Delay_Reason,
    COUNT(*) AS Occurrences
FROM shipment_tracking
WHERE Delay_Reason IS NOT NULL
GROUP BY Delay_Reason
ORDER BY Occurrences DESC;

-- 6.3 Orders with > 2 delayed checkpoints
SELECT 
    Order_ID,
    COUNT(*) AS Delay_Count
FROM shipment_tracking
WHERE Delay_Reason <> 'None'
GROUP BY Order_ID
HAVING COUNT(*) > 2;

-- Task 7: Advanced KPI Reposting
-- 7.1 Avg delivery delay per region
SELECT 
    r.Start_Location,
    AVG(DATEDIFF(o.Actual_Delivery_Date, o.Expected_Delivery_Date)) AS Avg_Delay_Days
FROM orders o
JOIN routes r ON o.Route_ID = r.Route_ID
GROUP BY r.Start_Location;

-- 7.2 On-Time Delivery %
SELECT 
    SUM(CASE WHEN Delivery_Status = 'On Time' THEN 1 ELSE 0 END) * 100.0 / COUNT(*) AS On_Time_Percentage
FROM orders;

-- 7.3 Avg traffic delay per route
SELECT 
    Route_ID,
    AVG(Traffic_Delay_Min) AS Avg_Traffic_Delay
FROM routes
GROUP BY Route_ID;
