-- 1) Sửa 4 giá trị ở cuối file  2) Supabase > SQL Editor > dán > Run
create table if not exists web_cfg(id int primary key default 1,pass text,menu jsonb default '[]',rule jsonb default '{}',lat float8,lng float8,open_at time,close_at time,paused boolean default false);
create table if not exists web_orders(id bigint generated always as identity primary key,at timestamptz default now(),data jsonb,done boolean default false);
alter table web_cfg enable row level security; alter table web_orders enable row level security;

create or replace function web_info() returns jsonb language sql security definer set search_path=public as $$
 select jsonb_build_object('menu',menu,'rule',rule,'lat',lat,'lng',lng,'from',to_char(open_at,'HH24:MI'),'to',to_char(close_at,'HH24:MI'),
 'open',not paused and case when open_at<=close_at then t>=open_at and t<close_at else t>=open_at or t<close_at end)
 from web_cfg,(select (now() at time zone 'Asia/Ho_Chi_Minh')::time t) x where id=1 $$;

create or replace function web_submit(p jsonb) returns bigint language plpgsql security definer set search_path=public as $$
declare i jsonb; m jsonb; L jsonb:='[]'; n bigint; q int;
begin
 if not coalesce((web_info()->>'open')::boolean,false) then raise exception 'Quán đang đóng cửa'; end if;
 if coalesce(p->>'phone','') !~ '^0[0-9]{9}$' then raise exception 'Số điện thoại chưa đúng'; end if;
 if length(p::text)>4000 or length(coalesce(p->>'addr',''))<5 or coalesce((p->>'km')::float8,-1) not between 0 and 30 then raise exception 'Kiểm tra lại địa chỉ'; end if;
 if (select count(*) from web_orders where not done and data->>'phone'=p->>'phone')>=3 or (select count(*) from web_orders where not done)>=50 then raise exception 'Đang có đơn chờ, bạn gọi quán giúp nhé'; end if;
 for i in select * from jsonb_array_elements(p->'items') loop
  select x into m from web_cfg,jsonb_array_elements(menu) x where x->>'id'=i->>'id';
  q:=(i->>'q')::int;
  if m is null or q is null or q<1 or q>50 then raise exception 'Món không hợp lệ'; end if;
  L:=L||jsonb_build_array(m||jsonb_build_object('q',q));
 end loop;
 if jsonb_array_length(L)=0 then raise exception 'Chưa chọn món'; end if;
 insert into web_orders(data) values(p||jsonb_build_object('items',L)) returning id into n; return n;
end $$;

create or replace function web_pos(p_pass text,p_menu jsonb,p_rule jsonb) returns jsonb language plpgsql security definer set search_path=public as $$
begin
 update web_cfg set menu=p_menu,rule=p_rule where id=1 and pass=p_pass;
 if not found then return '[]'; end if;
 return coalesce((select jsonb_agg(data||jsonb_build_object('wid',id) order by id) from web_orders where not done),'[]');
end $$;

create or replace function web_done(p_pass text,p_id bigint) returns boolean language plpgsql security definer set search_path=public as $$
begin
 update web_orders set done=true where id=p_id and not done and exists(select 1 from web_cfg where pass=p_pass);
 return found;
end $$;

-- SỬA: mã quán (SB.code trong index.html), toạ độ quán (Google Maps: bấm giữ vào quán), giờ mở, giờ đóng
insert into web_cfg(id,pass,lat,lng,open_at,close_at) values(1,'DAN_MA_QUAN',0,0,'10:00','22:00')
on conflict(id) do update set pass=excluded.pass,lat=excluded.lat,lng=excluded.lng,open_at=excluded.open_at,close_at=excluded.close_at;
