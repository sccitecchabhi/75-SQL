-- E-commerce SQL Analytics Project
-- Database: SQLite | Analysis date for Q3: 2026-12-08
-- Synthetic but realistic demonstration dataset; all queries below were executed.

-- 1. Top 3 products by revenue in each region
-- Business question: Finds the three highest-revenue products separately for every customer region.
WITH product_revenue AS (
 SELECT c.region, p.product_name,
        SUM(oi.quantity * oi.unit_price) AS revenue
 FROM orders o
 JOIN customers c ON c.customer_id=o.customer_id
 JOIN order_items oi ON oi.order_id=o.order_id
 JOIN products p ON p.product_id=oi.product_id
 WHERE o.status IN ('Completed','Shipped')
 GROUP BY c.region,p.product_name
),
ranked AS (
 SELECT region,product_name,revenue,
        ROW_NUMBER() OVER(PARTITION BY region ORDER BY revenue DESC) AS rn
 FROM product_revenue
)
SELECT region,product_name,ROUND(revenue,2) AS revenue,rn
FROM ranked WHERE rn<=3 ORDER BY region,rn;

-- 2. Month-over-month revenue and growth rate
-- Business question: Shows monthly sales and the percentage change from the preceding month.
WITH monthly AS (
 SELECT strftime('%Y-%m',o.order_date) AS month,
        SUM(oi.quantity*oi.unit_price) AS revenue
 FROM orders o JOIN order_items oi ON oi.order_id=o.order_id
 WHERE o.status IN ('Completed','Shipped')
 GROUP BY strftime('%Y-%m',o.order_date)
),
with_previous AS (
 SELECT month,revenue,
        LAG(revenue) OVER(ORDER BY month) AS previous_month_revenue
 FROM monthly
)
SELECT month,ROUND(revenue,2) AS revenue,
       ROUND(previous_month_revenue,2) AS previous_month_revenue,
       ROUND(100.0*(revenue-previous_month_revenue)/NULLIF(previous_month_revenue,0),2) AS growth_pct
FROM with_previous ORDER BY month;

-- 3. Customers with no purchase in the last 90 days
-- Business question: Identifies customers whose latest completed or shipped purchase was more than 90 days before 8 December 2026.
WITH last_purchase AS (
 SELECT c.customer_id,c.customer_name,c.region,
        MAX(o.order_date) AS last_order_date
 FROM customers c
 LEFT JOIN orders o
   ON o.customer_id=c.customer_id
  AND o.status IN ('Completed','Shipped')
 GROUP BY c.customer_id,c.customer_name,c.region
)
SELECT customer_id,customer_name,region,last_order_date
FROM last_purchase
WHERE last_order_date IS NULL
   OR julianday('2026-12-08')-julianday(last_order_date)>90
ORDER BY last_order_date;

-- 4. Customer lifetime value and customer ranking
-- Business question: Ranks customers by total historical revenue generated from completed and shipped orders.
WITH customer_sales AS (
 SELECT c.customer_id,c.customer_name,c.region,
        SUM(oi.quantity*oi.unit_price) AS lifetime_value
 FROM customers c
 JOIN orders o ON o.customer_id=c.customer_id
 JOIN order_items oi ON oi.order_id=o.order_id
 WHERE o.status IN ('Completed','Shipped')
 GROUP BY c.customer_id,c.customer_name,c.region
)
SELECT customer_id,customer_name,region,
       ROUND(lifetime_value,2) AS lifetime_value,
       RANK() OVER(ORDER BY lifetime_value DESC) AS value_rank
FROM customer_sales ORDER BY value_rank,customer_id;

-- 5. Running monthly revenue total
-- Business question: Tracks cumulative revenue as each month is added to the sales history.
WITH monthly AS (
 SELECT strftime('%Y-%m',o.order_date) AS month,
        SUM(oi.quantity*oi.unit_price) AS revenue
 FROM orders o JOIN order_items oi ON oi.order_id=o.order_id
 WHERE o.status IN ('Completed','Shipped')
 GROUP BY strftime('%Y-%m',o.order_date)
)
SELECT month,ROUND(revenue,2) AS monthly_revenue,
       ROUND(SUM(revenue) OVER(ORDER BY month
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW),2) AS running_revenue
FROM monthly ORDER BY month;

-- 6. Average order value by region
-- Business question: Compares the average completed/shipped order value across sales regions.
SELECT c.region,
       COUNT(DISTINCT o.order_id) AS total_orders,
       ROUND(SUM(oi.quantity*oi.unit_price)/COUNT(DISTINCT o.order_id),2) AS avg_order_value
FROM customers c
JOIN orders o ON o.customer_id=c.customer_id
JOIN order_items oi ON oi.order_id=o.order_id
WHERE o.status IN ('Completed','Shipped')
GROUP BY c.region
ORDER BY avg_order_value DESC;

-- 7. Products contributing to at least 10% of category revenue
-- Business question: Highlights products that account for at least 10% of their own category's revenue.
WITH product_category_sales AS (
 SELECT p.category,p.product_name,
        SUM(oi.quantity*oi.unit_price) AS product_revenue
 FROM products p
 JOIN order_items oi ON oi.product_id=p.product_id
 JOIN orders o ON o.order_id=oi.order_id
 WHERE o.status IN ('Completed','Shipped')
 GROUP BY p.category,p.product_name
),
category_totals AS (
 SELECT category,SUM(product_revenue) AS category_revenue
 FROM product_category_sales GROUP BY category
)
SELECT s.category,s.product_name,
       ROUND(s.product_revenue,2) AS product_revenue,
       ROUND(100.0*s.product_revenue/t.category_revenue,2) AS category_share_pct
FROM product_category_sales s
JOIN category_totals t ON t.category=s.category
WHERE s.product_revenue/t.category_revenue>=0.10
ORDER BY s.category,category_share_pct DESC;

-- 8. Repeat customers and their order counts
-- Business question: Lists customers who have made at least two valid purchases, along with their spend.
SELECT c.customer_id,c.customer_name,c.region,
       COUNT(DISTINCT o.order_id) AS purchase_count,
       ROUND(SUM(oi.quantity*oi.unit_price),2) AS total_spend
FROM customers c
JOIN orders o ON o.customer_id=c.customer_id
JOIN order_items oi ON oi.order_id=o.order_id
WHERE o.status IN ('Completed','Shipped')
GROUP BY c.customer_id,c.customer_name,c.region
HAVING COUNT(DISTINCT o.order_id)>=2
ORDER BY purchase_count DESC,total_spend DESC;

-- 9. First and most recent purchase date for each customer
-- Business question: Summarizes each customer's purchase history, including customers with no valid orders.
SELECT c.customer_id,c.customer_name,c.region,
       MIN(o.order_date) AS first_purchase,
       MAX(o.order_date) AS most_recent_purchase,
       COUNT(DISTINCT o.order_id) AS valid_orders
FROM customers c
LEFT JOIN orders o
  ON o.customer_id=c.customer_id
 AND o.status IN ('Completed','Shipped')
GROUP BY c.customer_id,c.customer_name,c.region
ORDER BY most_recent_purchase DESC;

-- 10. Order value compared with the customer's average order value
-- Business question: Compares every valid order with that customer's own average order value.
WITH order_totals AS (
 SELECT o.order_id,o.customer_id,o.order_date,
        SUM(oi.quantity*oi.unit_price) AS order_value
 FROM orders o
 JOIN order_items oi ON oi.order_id=o.order_id
 WHERE o.status IN ('Completed','Shipped')
 GROUP BY o.order_id,o.customer_id,o.order_date
),
benchmarked AS (
 SELECT ot.*,
        AVG(order_value) OVER(PARTITION BY customer_id) AS customer_avg_order
 FROM order_totals ot
)
SELECT b.order_id,c.customer_name,b.order_date,
       ROUND(b.order_value,2) AS order_value,
       ROUND(b.customer_avg_order,2) AS customer_avg_order,
       CASE WHEN b.order_value>b.customer_avg_order THEN 'Above average'
            WHEN b.order_value<b.customer_avg_order THEN 'Below average'
            ELSE 'Average' END AS order_comparison
FROM benchmarked b
JOIN customers c ON c.customer_id=b.customer_id
ORDER BY b.customer_id,b.order_date;
