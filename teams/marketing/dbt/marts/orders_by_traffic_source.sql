select
    u.traffic_source,
    count(*) as orders,
    countif(o.status = 'Cancelled') as cancelled_orders,
    countif(o.status = 'Returned') as returned_orders,
    count(distinct o.user_id) as customers,
    round(count(*) / count(distinct o.user_id), 2) as orders_per_customer
from {{ ref('stg_orders') }} as o
join {{ ref('stg_users') }} as u using (user_id)
group by u.traffic_source
