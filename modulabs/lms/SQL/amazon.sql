-- 데이터 정제

CREATE OR REPLACE TABLE products AS
SELECT
  *,                                                     -- 원본 필드 전부 유지
  split_part(category, '|', 1)                     AS main_category,   -- 대분류
  string_split(category, '|')[-1]                  AS sub_category,    -- 가장 세부 분류
  TRY_CAST(replace(replace(CAST(discounted_price AS VARCHAR), '₹', ''), ',', '') AS DOUBLE) AS price,
  TRY_CAST(replace(replace(CAST(actual_price AS VARCHAR), '₹', ''), ',', '') AS DOUBLE)     AS original_price,
  TRY_CAST(replace(CAST(discount_percentage AS VARCHAR), '%', '') AS INTEGER)               AS discount_pct,
  TRY_CAST(CAST(rating AS VARCHAR) AS DOUBLE)                                               AS rating_num,
  TRY_CAST(replace(CAST(rating_count AS VARCHAR), ',', '') AS INTEGER)                      AS rating_cnt,
  len(string_split(user_id, ','))                  AS review_count     -- 과제 팁의 리뷰 수 계산
FROM amazon
QUALIFY row_number() OVER (PARTITION BY product_id) = 1;

SELECT round(avg(rating_num), 2)                AS avg_rating,
       quantile_cont(rating_num, 0.50)          AS median,
       quantile_cont(rating_num, 0.75)          AS top_25pct,
       quantile_cont(rating_num, 0.90)          AS top_10pct
FROM products;



-- 1. 반값 이하로 할인 중인 인기 상품

SELECT product_name, main_category, original_price, price,
       discount_pct, rating_num, rating_cnt
FROM products
WHERE discount_pct >= 50
  AND rating_num >= 4.3
  AND rating_cnt >= 1000
ORDER BY rating_cnt DESC
LIMIT 100;


-- 2. 카테고리별 평점 TOP 3

SELECT main_category, ranking, product_name, rating_num, rating_cnt
FROM (
  SELECT *,
         row_number() OVER (PARTITION BY main_category
                            ORDER BY rating_num DESC, rating_cnt DESC) AS ranking
  FROM products
  WHERE rating_cnt >= 500
)
WHERE ranking <= 3
ORDER BY main_category, ranking;


-- 3. 평점 좋은 브랜드 TOP 10

SELECT lower(split_part(product_name, ' ', 1)) AS brand,        -- 상품명 첫 단어 = 브랜드
       count(*)                          AS product_cnt,         -- 브랜드 상품 수
       round(avg(rating_num), 2)         AS avg_rating,          -- 평균 평점
       sum(rating_cnt)                   AS total_reviews,       -- 리뷰 수 합계
       arg_max(product_name, rating_cnt) AS best_product,        -- 리뷰가 가장 많은 상품 이름
       max(rating_cnt)                   AS best_product_reviews -- 그 상품의 리뷰 수
FROM products
GROUP BY brand
HAVING count(*) >= 5                                             -- 상품 5개 이상 브랜드만
ORDER BY avg_rating DESC, total_reviews DESC
LIMIT 10;


-- 4. 리뷰에서 칭찬이 많은 상품

WITH titles AS (
  SELECT product_name, rating_num, rating_cnt, trim(t.title) AS title
  FROM products,
       unnest(string_split(review_title, ',')) AS t(title)
)
SELECT product_name, rating_num, rating_cnt,
       count(*) AS total_reviews,
       count(*) FILTER (WHERE regexp_matches(lower(title),
             'excellent|awesome|amazing|perfect|best|superb|great')) AS praise_reviews,
       round(praise_reviews / total_reviews * 100, 1) AS praise_pct
FROM titles
GROUP BY product_name, rating_num, rating_cnt
HAVING count(*) >= 5
ORDER BY praise_pct DESC, rating_cnt DESC
LIMIT 50;


-- 5. 지금 보는 상품과 비슷한 상품

CREATE OR REPLACE TABLE similar_products AS
SELECT *
FROM (
  SELECT a.product_id   AS base_id,
         a.product_name AS base_name,
         b.product_id   AS rec_id,
         b.product_name AS rec_name,
         b.price, b.rating_num, b.rating_cnt,
         row_number() OVER (PARTITION BY a.product_id
                            ORDER BY b.rating_num DESC, b.rating_cnt DESC) AS ranking
  FROM products a
  JOIN products b
    ON a.sub_category = b.sub_category                  -- 같은 세부 카테고리
   AND a.product_id <> b.product_id                     -- 자기 자신 제외
   AND b.price BETWEEN a.price * 0.7 AND a.price * 1.3  -- 가격 ±30%
   AND b.rating_num >= a.rating_num                     -- 평점 같거나 더 높음
)
WHERE ranking <= 3;


-- 예시 상품
SELECT * FROM similar_products
WHERE base_id = 'B07JW9H4J1'
ORDER BY ranking;

